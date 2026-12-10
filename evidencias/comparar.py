#!/usr/bin/env python3
"""
comparar.py - BASELINE x FAULT-TOLERANT com as quatro falhas ligadas.

Uso (na raiz do repositorio):
    python3 evidencias/comparar.py --rapido     # validacao (30 compras)
    python3 evidencias/comparar.py              # rodada oficial

Variaveis (padrao entre parenteses):
    FAULT_FLIGHT_P (0.02)  FAULT_FLIGHT_TTL_SEC (6)
    FAULT_SELL_P (0.02)    FAULT_SELL_TTL_SEC (4)
    FAULT_CONVERT_P (0.10) FAULT_CONVERT_TTL_SEC (0)
    FAULT_BONUS_P (0.04)   FAULT_BONUS_TTL_SEC (4)
    COMPRAS (300)  INTERVALO (0.2 s entre disparos)  CATALOG_SEATS (100)
    ESPERA_S (90)  CLIENTE_TIMEOUT_S (120)  IMDTRAVEL_HOST_PORT (18080)
    TAG_BASE (BASELINE)  TAG_FT (FAULT-TOLERANT)

Requer: python3 >= 3.8, git, docker compose.
"""
import collections
import csv
import datetime
import json
import math
import os
import platform
import shutil
import subprocess
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.request

RAPIDO = "--rapido" in sys.argv
SERVICOS = ["airlineshub", "exchange", "fidelity", "imdtravel"]
VOOS = ["IMD100", "IMD200", "IMD300"]
DIAS = ["2026-12-0%d" % d for d in range(1, 8)]
PRAZO_MS = 5000
CODIGOS = ["200", "409", "500", "502", "503", "504", "000"]


def cfg(nome, padrao):
    return os.environ.get(nome) or str(padrao)


FALHAS = {
    "FAULT_FLIGHT_P": cfg("FAULT_FLIGHT_P", 0.02),
    "FAULT_FLIGHT_TTL_SEC": cfg("FAULT_FLIGHT_TTL_SEC", 6),
    "FAULT_SELL_P": cfg("FAULT_SELL_P", 0.02),
    "FAULT_SELL_TTL_SEC": cfg("FAULT_SELL_TTL_SEC", 4),
    "FAULT_CONVERT_P": cfg("FAULT_CONVERT_P", 0.10),
    "FAULT_CONVERT_TTL_SEC": cfg("FAULT_CONVERT_TTL_SEC", 0),
    "FAULT_BONUS_P": cfg("FAULT_BONUS_P", 0.04),
    "FAULT_BONUS_TTL_SEC": cfg("FAULT_BONUS_TTL_SEC", 4),
}
COMPRAS = int(cfg("COMPRAS", 30 if RAPIDO else 300))
INTERVALO = float(cfg("INTERVALO", 0.2))
SEATS = int(cfg("CATALOG_SEATS", 100))
ESPERA_S = int(cfg("ESPERA_S", 30 if RAPIDO else 90))
TIMEOUT_S = float(cfg("CLIENTE_TIMEOUT_S", 120))
PORTA = cfg("IMDTRAVEL_HOST_PORT", 18080)
URL = "http://localhost:" + PORTA
VERSOES = [("baseline", cfg("TAG_BASE", "BASELINE")),
           ("fault-tolerant", cfg("TAG_FT", "FAULT-TOLERANT"))]


def ambiente():
    """Ambiente do compose sem nada herdado que mude o comportamento de uma versao."""
    prefixos = ("FAULT_", "CATALOG_", "EXCHANGE_", "SELL_", "COMPOSE_", "DEADLINE_",
                "FLIGHT_", "CONVERT_", "BONUS_", "BREAKER_", "RETRY_", "RATE_",
                "PRICE_", "MAX_INFLIGHT")
    env = {k: v for k, v in os.environ.items() if not k.startswith(prefixos)}
    env["IMAGE_TAG"] = "parte2"
    env["IMDTRAVEL_HOST_PORT"] = PORTA
    return env


def rodar(cmd, check=True, timeout=900):
    p = subprocess.run(cmd, env=ambiente(), stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                       universal_newlines=True, errors="replace", timeout=timeout)
    if check and p.returncode != 0:
        raise RuntimeError("falhou: %s\n%s" % (" ".join(cmd), p.stderr[-2000:]))
    return p.stdout


SEM_PROXY = urllib.request.build_opener(urllib.request.ProxyHandler({}))


def http(url, dados=None, cabecalhos=None, timeout=10):
    """(status, corpo). status 000 = sem resposta."""
    req = urllib.request.Request(url, data=dados, headers=cabecalhos or {})
    try:
        with SEM_PROXY.open(req, timeout=timeout) as r:
            return str(r.status), r.read().decode("utf-8", "replace")
    except urllib.error.HTTPError as e:
        return str(e.code), e.read().decode("utf-8", "replace")
    except Exception as e:  # recusa, timeout, conexao fechada
        return "000", "%s: %s" % (type(e).__name__, e)


def como_json(texto):
    try:
        return json.loads(texto)
    except ValueError:
        return None


def salvar(caminho, texto):
    with open(caminho, "w", encoding="utf-8") as f:
        f.write(texto)


def objetos(x):
    """Todos os dicionarios dentro de x (como o '.. | objects' do cenario.sh)."""
    if isinstance(x, dict):
        yield x
        x = list(x.values())
    if isinstance(x, list):
        for v in x:
            yield from objetos(v)


def numero(v):
    return isinstance(v, (int, float)) and not isinstance(v, bool) and math.isfinite(v)


def taxa_invalida(venda):
    brl, usd = venda.get("valueBRL"), venda.get("valueUSD")
    if not (numero(brl) and numero(usd) and usd > 0):
        return True
    return not 5.0 - 1e-4 <= brl / usd <= 6.0 + 1e-4


# --- carga ----------------------------------------------------------------------------------

def disparar(pasta, prefixo, usuario):
    linhas = [None] * COMPRAS
    parar = threading.Event()

    def comprar(i, t0):
        cid = "%s-%04d" % (prefixo, i + 1)
        voo, dia = VOOS[i % 3], DIAS[i % 7]  # 3 e 7 primos entre si: cobre os 21 pares
        corpo = json.dumps({"flight": voo, "day": dia, "user": usuario}).encode()
        ini = time.monotonic()
        status, resp = http(URL + "/buyTicket", corpo,
                            {"Content-Type": "application/json", "X-Correlation-Id": cid},
                            TIMEOUT_S)
        fim = time.monotonic()
        j = como_json(resp)
        j = j if isinstance(j, dict) else {}
        erro = "" if status == "201" else str(j.get("detail") or j.get("error") or resp)[:200]
        linhas[i] = {"seq": i + 1, "cid": cid, "flight": voo, "day": dia, "user": usuario,
                     "inicio_s": round(ini - t0, 3), "status": status,
                     "tempo_ms": int(round((fim - ini) * 1000)),
                     "valueBRL": j.get("valueBRL", ""), "rate": j.get("rate", ""),
                     "erro": erro}

    def vigiar_status():
        with open(os.path.join(pasta, "status-durante.jsonl"), "w") as f:
            while not parar.is_set():
                st, resp = http(URL + "/status", timeout=3)
                if st not in ("000", "404"):  # guarda tambem 503 etc.
                    f.write(json.dumps({"ts": datetime.datetime.now().isoformat(), "http": st,
                                        "corpo": como_json(resp) or resp}) + "\n")
                    f.flush()
                parar.wait(2)

    vigia = threading.Thread(target=vigiar_status, daemon=True)
    vigia.start()
    threads = []
    t0 = time.monotonic()
    for i in range(COMPRAS):
        # agenda fixa: a mesma carga oferecida as duas versoes, mesmo que uma trave
        time.sleep(max(0.0, t0 + i * INTERVALO - time.monotonic()))
        t = threading.Thread(target=comprar, args=(i, t0))
        t.start()
        threads.append(t)
    for t in threads:
        t.join()
    parar.set()
    vigia.join()
    caminho = os.path.join(pasta, "status-durante.jsonl")
    if os.path.getsize(caminho) == 0:
        os.remove(caminho)
    with open(os.path.join(pasta, "requisicoes.csv"), "w", newline="", encoding="utf-8") as f:
        w = csv.DictWriter(f, fieldnames=list(linhas[0]))
        w.writeheader()
        w.writerows(linhas)
    return linhas


# --- uma versao -----------------------------------------------------------------------------

def ler_eventos(pasta, dc):
    eventos = {}
    for s in SERVICOS:
        bruto = rodar(dc + ["logs", "--no-log-prefix", "--no-color", s], check=False)
        salvar(os.path.join(pasta, "log-%s.jsonl" % s), bruto)
        objs = (como_json(l) for l in bruto.splitlines() if l.startswith("{"))
        eventos[s] = collections.Counter(o.get("event") for o in objs if isinstance(o, dict))
    return eventos


def executar(nome, dc, pasta, prefixo, usuario):
    print("\n== %s: estado limpo e subida" % nome, flush=True)
    rodar(dc + ["down", "-v", "--remove-orphans"])
    rodar(dc + ["up", "-d", "--wait", "--force-recreate"])
    print("== %s: %d compras, uma a cada %ss" % (nome, COMPRAS, INTERVALO), flush=True)
    linhas = disparar(pasta, prefixo, usuario)
    print("== %s: esperando %d s (Fidelity voltar e pendentes)" % (nome, ESPERA_S), flush=True)
    time.sleep(ESPERA_S)

    st, resp = http(URL + "/status", timeout=5)
    if st not in ("000", "404"):
        salvar(os.path.join(pasta, "status-depois.json"),
               json.dumps({"http": st, "corpo": como_json(resp) or resp}))

    problemas = []
    st, resp = http(URL + "/sales", timeout=60)
    salvar(os.path.join(pasta, "sales.json"), resp)
    vendas = None
    if st == "200" and como_json(resp) is not None:
        vendas = [o for o in objetos(como_json(resp)) if o.get("user") == usuario]
    else:
        problemas.append("GET /sales falhou (status %s)" % st)

    creditos = None
    limite = time.monotonic() + 60
    while creditos is None and time.monotonic() < limite:
        bruto = rodar(dc + ["exec", "-T", "imdtravel", "curl", "-s", "--max-time", "5",
                            "http://fidelity:8080/points?user=" + usuario], check=False)
        j = como_json(bruto)
        if isinstance(j, dict) and isinstance(j.get("entries"), list):
            creditos = [e.get("cid") for e in j["entries"]]
            salvar(os.path.join(pasta, "points.json"), bruto)
        else:
            time.sleep(2)
    if creditos is None:
        problemas.append("GET /points nao respondeu")

    # Logs ANTES de ler o estoque: a leitura usa GET /flight, que tambem sofre falha e
    # entraria na contagem de injecoes.
    ev = ler_eventos(pasta, dc)

    print("== %s: lendo estoque dos 21 pares" % nome, flush=True)
    estoque = []
    for voo in VOOS:
        for dia in DIAS:
            bruto = rodar(dc + ["exec", "-T", "airlineshub", "curl", "-s", "--max-time", "60",
                                "http://localhost:8080/flight?flight=%s&day=%s" % (voo, dia)],
                          check=False)
            j = como_json(bruto)
            restante = j.get("seatsAvailable") if isinstance(j, dict) else None
            estoque.append((voo, dia, restante))
    salvar(os.path.join(pasta, "estoque.csv"), "flight,day,seatsAvailable\n" +
           "".join("%s,%s,%s\n" % e for e in estoque))

    consumidos = None
    if all(isinstance(e[2], int) for e in estoque):
        consumidos = sum(SEATS - e[2] for e in estoque)
        if any(e[2] == 0 for e in estoque):
            problemas.append("algum par (voo, dia) esgotou: aumente CATALOG_SEATS")
    else:
        problemas.append("leitura de estoque incompleta")

    ah, ex, fi = ev["airlineshub"], ev["exchange"], ev["fidelity"]
    # falha.aplicada no AirlinesHub = /flight + /sell; so o /sell (omissao) gera
    # resposta.omitida, entao a diferenca sao as requisicoes de Tempo.
    injecoes = collections.OrderedDict([
        ("Tempo /flight (requisicoes afetadas)",
         max(0, ah["falha.aplicada"] - ah["resposta.omitida"])),
        ("Omissao /sell (respostas omitidas)", ah["resposta.omitida"]),
        ("Resposta /convert (falha.corrupcao)", ex["falha.corrupcao"]),
        ("Crash /bonus (falha.crash.inicio)", fi["falha.crash.inicio"]),
    ])
    omitidas = set()
    with open(os.path.join(pasta, "log-airlineshub.jsonl"), encoding="utf-8") as f:
        for l in f:
            o = como_json(l) if l.startswith("{") else None
            if isinstance(o, dict) and o.get("event") == "resposta.omitida":
                omitidas.add(o.get("cid"))
    m = metricas(linhas, vendas, creditos, consumidos)
    afetadas = [l["status"] for l in linhas if l["cid"] in omitidas]
    m["Compras com /sell omitido: respondidas 200"] = afetadas.count("200")
    m["Compras com /sell omitido: outra resposta"] = len(afetadas) - afetadas.count("200")
    janelas = {s: ev[s]["falha.disparada"] for s in ("airlineshub", "exchange", "fidelity")}
    configuradas = sum(ev[s]["falha.configurada"] for s in janelas)
    esperadas = sum(float(v) > 0 for k, v in FALHAS.items() if k.endswith("_P"))
    if configuradas != esperadas:
        problemas.append("falha.configurada=%d, esperado %d" % (configuradas, esperadas))
    for k, v in injecoes.items():
        if v == 0:
            problemas.append("falha nunca injetada: " + k)

    return m, injecoes, janelas, problemas


def metricas(linhas, vendas, creditos, consumidos):
    m = collections.OrderedDict()
    cont = collections.Counter(l["status"] for l in linhas)
    tempos = sorted(l["tempo_ms"] for l in linhas)
    m["Compras tentadas"] = len(linhas)
    m["Concluidas (201)"] = cont["201"]
    for c in CODIGOS:
        m["Respostas " + ("sem resposta" if c == "000" else c)] = cont[c]
    m["Outros codigos"] = sum(v for k, v in cont.items() if k not in CODIGOS + ["201"])
    m["Tempo medio (ms)"] = int(round(sum(tempos) / len(tempos)))
    m["Tempo p95 (ms)"] = tempos[math.ceil(0.95 * len(tempos)) - 1]
    m["Tempo maximo (ms)"] = tempos[-1]
    m["Acima de %d ms" % PRAZO_MS] = sum(t > PRAZO_MS for t in tempos)
    pontas = []
    for l in linhas:
        ini = l["inicio_s"]
        pontas += [(ini, 1), (ini + l["tempo_ms"] / 1000.0, -1)]
    atual = pico = 0
    for _, d in sorted(pontas):
        atual += d
        pico = max(pico, atual)
    m["Concorrencia maxima observada"] = pico

    tem_v, tem_c = vendas is not None, creditos is not None
    m["Vendas em /sales"] = len(vendas) if tem_v else "?"
    m["Vendas com taxa invalida"] = sum(map(taxa_invalida, vendas)) if tem_v else "?"
    m["Assentos consumidos"] = consumidos if consumidos is not None else "?"
    # negativo = mais vendas registradas do que assentos consumidos
    m["Assentos sem venda registrada"] = (consumidos - len(vendas)
                                          if tem_v and consumidos is not None else "?")
    ok = {l["cid"] for l in linhas if l["status"] == "201"}
    unicos = set(creditos) if tem_c else set()
    m["Bonus devidos (vendas em /sales)"] = len(vendas) if tem_v else "?"
    m["Bonus devidos (assentos consumidos)"] = m["Assentos consumidos"]
    m["Bonus creditados (entradas em /points)"] = len(creditos) if tem_c else "?"
    m["Compras 201 sem bonus"] = len(ok - unicos) if tem_c else "?"
    m["Creditos de compras sem 201"] = len(unicos - ok) if tem_c else "?"
    m["Creditos duplicados (mesmo cid)"] = len(creditos) - len(unicos) if tem_c else "?"
    return m


# --- relatorio ------------------------------------------------------------------------------

def maquina():
    mem = "?"
    try:
        mem = "%.1f GiB" % (os.sysconf("SC_PAGE_SIZE") * os.sysconf("SC_PHYS_PAGES") / 2 ** 30)
    except (ValueError, OSError, AttributeError):
        pass
    info = [("SO", platform.platform()), ("Arquitetura", platform.machine()),
            ("CPUs", os.cpu_count()), ("Memoria", mem),
            ("Python", platform.python_version()),
            ("Docker", rodar(["docker", "version", "--format", "{{.Server.Version}}"], False)),
            ("Compose", rodar(["docker", "compose", "version", "--short"], False))]
    for s in ("airlineshub", "exchange", "fidelity"):
        img = "gibeonufrn/imdtravel-%s:parte2" % s
        info.append((img, rodar(["docker", "image", "inspect", "--format", "{{.Id}}", img],
                                False)))
    return ["- %s: %s" % (k, str(v).strip() or "?") for k, v in info]


def resumo(saida, res, commits):
    a, b = (res[n] for n, _ in VERSOES)
    cab = "| %s | " + " | ".join(t for _, t in VERSOES) + " |"
    md = ["# Comparacao BASELINE x FAULT-TOLERANT", ""]
    if RAPIDO:
        md += ["**MODO RAPIDO: so validacao, nao usar como evidencia.**", ""]
    probs = ["%s: %s" % (n, p) for n, _ in VERSOES for p in res[n][3]]
    if probs:
        md += ["## ATENCAO: ESTA RODADA NAO VALE", ""] + ["- " + p for p in probs] + [""]
    md += [cab % "Medida", "|---|---|---|"]
    md += ["| %s | %s | %s |" % (k, a[0][k], b[0][k]) for k in a[0]]
    md += ["", "## Falhas injetadas", "", cab % "Falha", "|---|---|---|"]
    md += ["| %s | %s | %s |" % (k, a[1][k], b[1][k]) for k in a[1]]
    md += ["| Janelas abertas em %s | %s | %s |" % (s, a[2][s], b[2][s]) for s in a[2]]
    md += ["", "## Parametros", ""]
    md += ["- %s=%s" % kv for kv in FALHAS.items()]
    md += ["- COMPRAS=%d INTERVALO=%s CATALOG_SEATS=%d" % (COMPRAS, INTERVALO, SEATS),
           "- ESPERA_S=%d CLIENTE_TIMEOUT_S=%s prazo=%d ms" % (ESPERA_S, TIMEOUT_S, PRAZO_MS),
           "- IMAGE_TAG=parte2 nas duas versoes"]
    md += ["- commit %s: %s" % (t, commits[t]) for _, t in VERSOES]
    md += ["", "## Maquina", ""] + maquina() + [""]
    salvar(os.path.join(saida, "resumo.md"), "\n".join(md))
    print("\n" + "\n".join(md))
    return probs


def main():
    raiz = rodar(["git", "rev-parse", "--show-toplevel"]).strip()
    commits = {t: rodar(["git", "-C", raiz, "rev-parse", "--short", t + "^{commit}"]).strip()
               for _, t in VERSOES}
    agora = datetime.datetime.now()
    saida = os.path.join(raiz, "evidencias", "comparacao",
                         agora.strftime("%Y%m%d-%H%M%S") + ("-rapido" if RAPIDO else ""))
    os.makedirs(saida)
    override = os.path.join(saida, "override.yml")
    linhas = ["services:"]
    for svc, chaves in (("airlineshub", ("FLIGHT", "SELL")), ("exchange", ("CONVERT",)),
                        ("fidelity", ("BONUS",))):
        linhas += ["  %s:" % svc, "    environment:"]
        for c in chaves:
            for suf in ("P", "TTL_SEC"):
                k = "FAULT_%s_%s" % (c, suf)
                linhas.append('      %s: "%s"' % (k, FALHAS[k]))
        if svc == "airlineshub":
            linhas.append('      CATALOG_SEATS: "%d"' % SEATS)
    salvar(override, "\n".join(linhas) + "\n")
    print("Parametros:", json.dumps(FALHAS))

    tmp = tempfile.mkdtemp(prefix="imdcmp-")
    stacks, res = {}, {}
    try:
        for nome, tag in VERSOES:  # prepara e constroi tudo antes de medir
            wt = os.path.join(tmp, nome)
            rodar(["git", "-C", raiz, "worktree", "add", "--detach", wt, tag])
            arq = next((os.path.join(wt, f) for f in ("docker-compose.yml", "compose.yaml",
                                                      "docker-compose.yaml", "compose.yml")
                        if os.path.isfile(os.path.join(wt, f))), None)
            if not arq:
                raise RuntimeError("sem arquivo de compose na raiz da tag " + tag)
            # projeto proprio: nao toca nos containers nem nos volumes do seu ambiente
            stacks[nome] = ["docker", "compose", "-p", "imdcmp-" + nome,
                            "--project-directory", wt, "-f", arq, "-f", override]
            print("== %s: construindo imdtravel e baixando imagens" % nome, flush=True)
            rodar(stacks[nome] + ["pull", "airlineshub", "exchange", "fidelity"])
            rodar(stacks[nome] + ["build", "imdtravel"])
        prefixo = "cmp" + agora.strftime("%H%M%S")  # mesmos cids nas duas versoes
        for nome, _ in VERSOES:
            pasta = os.path.join(saida, nome)
            os.makedirs(pasta)
            try:
                res[nome] = executar(nome, stacks[nome], pasta, prefixo, "u-" + prefixo)
            except BaseException:
                ler_eventos(pasta, stacks[nome])
                raise
            finally:
                rodar(stacks[nome] + ["down", "-v", "--remove-orphans"], check=False)
        probs = resumo(saida, res, commits)
        print("\nSaidas em", saida)
        return 1 if probs else 0
    finally:
        for nome, _ in VERSOES:
            rodar(["git", "-C", raiz, "worktree", "remove", "--force",
                   os.path.join(tmp, nome)], check=False)
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(130)
    except RuntimeError as e:
        sys.exit(str(e))
