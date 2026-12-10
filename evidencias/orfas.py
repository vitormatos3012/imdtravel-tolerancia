#!/usr/bin/env python3
"""
orfas.py - derruba o IMDTravel (FAULT-TOLERANT) com um /sell em voo e mostra a recuperacao.

Uso (na raiz do repositorio, com comparar.py ao lado):  python3 evidencias/orfas.py
Rode depois das medicoes, nunca junto: a carga extra distorce os tempos.
"""
import datetime
import json
import os
import shutil
import sys
import tempfile
import threading
import time

sys.dont_write_bytecode = True
import comparar as c

c.PORTA = os.environ.get("ORFAS_PORT", "18081")
URL = "http://localhost:" + c.PORTA
TAG = c.cfg("TAG_FT", "FAULT-TOLERANT")
# So desta demonstracao: omissao certa no /sell e prazos folgados, para o processo morrer
# com a compra ainda em SELLING.
OVERRIDE = """services:
  airlineshub:
    environment:
      FAULT_SELL_P: "1"
      FAULT_SELL_TTL_SEC: "20"
  imdtravel:
    environment:
      SELL_TIMEOUT_MS: "15000"
      DEADLINE_MS: "20000"
"""
saida_txt = []
falhas = []


def dizer(texto):
    print(texto, flush=True)
    saida_txt.append(texto)


def verificar(descricao, ok):
    dizer("  %s %s" % ("ok" if ok else "FALHOU", descricao))
    if not ok:
        falhas.append(descricao)


def eventos(dc, servico):
    bruto = c.rodar(dc + ["logs", "--no-log-prefix", "--no-color", servico])
    objs = (c.como_json(l) for l in bruto.splitlines() if l.startswith("{"))
    return bruto, [o for o in objs if isinstance(o, dict)]


def assentos(dc):
    j = c.como_json(c.rodar(dc + ["exec", "-T", "airlineshub", "curl", "-s", "--max-time", "30",
                                  "http://localhost:8080/flight?flight=IMD200&day=2026-12-05"]))
    return j["seatsAvailable"]


def demonstrar(dc, pasta):
    cid = "orfa-%d" % int(time.time())
    corpo = json.dumps({"flight": "IMD200", "day": "2026-12-05", "user": cid}).encode()
    cab = {"Content-Type": "application/json", "X-Correlation-Id": cid}

    c.rodar(dc + ["down", "-v", "--remove-orphans"])
    c.rodar(dc + ["up", "-d", "--wait"])
    antes = assentos(dc)

    dizer("1. compra %s (o /sell vai ser omitido)" % cid)
    primeira = {}
    t = threading.Thread(target=lambda: primeira.update(
        r=c.http(URL + "/buyTicket", corpo, cab, 60)))
    t.start()
    limite = time.monotonic() + 15
    while not any(o.get("event") == "falha.aplicada" and o.get("cid") == cid
                  for o in eventos(dc, "airlineshub")[1]):
        if time.monotonic() > limite or not t.is_alive():
            raise RuntimeError("o /sell omitido nao apareceu no log do AirlinesHub; resposta: %s"
                               % (primeira.get("r"),))
        time.sleep(0.2)
    time.sleep(1.5)  # o /sell leva ate 900 ms para vender

    dizer("2. matando o IMDTravel com a venda em voo")
    c.rodar(dc + ["kill", "imdtravel"])
    t.join()
    verificar("o cliente ficou sem resposta (%s)" % primeira["r"][0], primeira["r"][0] == "000")

    dizer("3. religando o IMDTravel (mesmo volume)")
    c.rodar(dc + ["start", "imdtravel"])
    limite = time.monotonic() + 90
    while c.http(URL + "/health", timeout=2)[0] != "200":
        if time.monotonic() > limite:
            raise RuntimeError("o IMDTravel nao voltou")
        time.sleep(1)
    rec = [o for o in eventos(dc, "imdtravel")[1]
           if o.get("event") == "venda.incerta.recuperada" and o.get("cid") == cid]
    for o in rec:
        dizer("     " + json.dumps(o, ensure_ascii=False))
    verificar("log venda.incerta.recuperada com o cid", len(rec) == 1)

    dizer("4. o cliente repete a compra com o mesmo X-Correlation-Id")
    status, resp = c.http(URL + "/buyTicket", corpo, cab, 60)
    dizer("     %s %s" % (status, resp))
    verificar("resposta 200 unknown", status == "200" and "unknown" in resp.lower())

    vendidos = [o for o in eventos(dc, "airlineshub")[1]
                if o.get("event") == "requisicao.recebida" and o.get("cid") == cid
                and str(o.get("path", "")).startswith("/sell")]
    verificar("um unico /sell chegou ao AirlinesHub (%d)" % len(vendidos), len(vendidos) == 1)
    depois = assentos(dc)
    verificar("um assento consumido (%d -> %d)" % (antes, depois), antes - depois == 1)
    st, vendas = c.http(URL + "/sales", timeout=30)
    c.salvar(os.path.join(pasta, "sales.json"), vendas)
    verificar("compra nao aparece em /sales como concluida",
              st == "200" and not any(o.get("user") == cid for o in c.objetos(json.loads(vendas))))


def main():
    raiz = c.rodar(["git", "rev-parse", "--show-toplevel"]).strip()
    pasta = os.path.join(raiz, "evidencias", "orfas",
                         datetime.datetime.now().strftime("%Y%m%d-%H%M%S"))
    os.makedirs(pasta)
    override = os.path.join(pasta, "override.yml")
    c.salvar(override, OVERRIDE)
    tmp = tempfile.mkdtemp(prefix="imdorf-")
    wt = os.path.join(tmp, "ft")
    dc = None
    try:
        c.rodar(["git", "-C", raiz, "worktree", "add", "--detach", wt, TAG])
        dc = ["docker", "compose", "-p", "imdorfas", "--project-directory", wt,
              "-f", os.path.join(wt, "docker-compose.yml"), "-f", override]
        c.rodar(dc + ["build", "imdtravel"])
        demonstrar(dc, pasta)
        dizer("== PASSOU" if not falhas else "== FALHOU (%d)" % len(falhas))
        return 1 if falhas else 0
    finally:
        if dc:
            for s in c.SERVICOS:
                c.salvar(os.path.join(pasta, "log-%s.jsonl" % s),
                         c.rodar(dc + ["logs", "--no-log-prefix", "--no-color", s], check=False))
            c.rodar(dc + ["down", "-v", "--remove-orphans"], check=False)
        c.salvar(os.path.join(pasta, "saida.txt"), "\n".join(saida_txt) + "\n")
        c.rodar(["git", "-C", raiz, "worktree", "remove", "--force", wt], check=False)
        shutil.rmtree(tmp, ignore_errors=True)
        print("Saidas em", pasta)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except RuntimeError as e:
        sys.exit(str(e))
