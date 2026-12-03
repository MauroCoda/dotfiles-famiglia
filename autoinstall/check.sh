#!/usr/bin/env bash
# Verifica autoinstall/autoinstall.yaml senza installare nulla:
#  - YAML valido, unica chiave in cima "autoinstall" (come la vuole /cdrom/autoinstall.yaml)
#  - schema JSON ufficiale di subiquity (autoinstall-schema.json, scaricato da GitHub e tenuto in cache)
#  - solo chiavi note, identity e storage interattivi, nessuna password nel file
#  - copia di firstboot.sh incorporata identica al file; sintassi di firstboot.sh e dei late-commands
#  - late-commands eseguiti per prova in una cartella temporanea al posto di /target (curtin finto)
# Uso:  autoinstall/check.sh            controlla
#       autoinstall/check.sh --sync     copia firstboot.sh dentro autoinstall.yaml, poi controlla
#       SCHEMA=/percorso/autoinstall-schema.json autoinstall/check.sh   schema locale
# Serve python3 con yaml e jsonschema (apt: python3-yaml python3-jsonschema).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
YAML="$HERE/autoinstall.yaml"
FIRSTBOOT="$HERE/firstboot.sh"
SCHEMA_URL="https://raw.githubusercontent.com/canonical/subiquity/main/autoinstall-schema.json"
CACHE="${XDG_CACHE_HOME:-$HOME/.cache}/famiglia-setup"

if [[ -z "${SCHEMA:-}" ]]; then
  SCHEMA="$CACHE/autoinstall-schema.json"
  mkdir -p "$CACHE"
  if curl -fsSL --max-time 20 -o "$SCHEMA.new" "$SCHEMA_URL"; then
    mv "$SCHEMA.new" "$SCHEMA"
  elif [[ -s "$SCHEMA" ]]; then
    echo "⚠ schema non scaricabile, uso la copia in cache $SCHEMA" >&2
  else
    echo "✘ schema non scaricabile da $SCHEMA_URL (usa SCHEMA=file)" >&2; exit 1
  fi
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

python3 -I - "$YAML" "$FIRSTBOOT" "$SCHEMA" "$WORK" "${1:-}" <<'PY'
import json, os, re, subprocess, sys
import jsonschema, yaml

yaml_path, firstboot_path, schema_path, work, mode = sys.argv[1:6]
BEGIN, END = "<<'FIRSTBOOT_EOF'", "FIRSTBOOT_EOF"
failures = []

def check(cond, msg):
    print(("✔ " if cond else "✘ ") + msg)
    if not cond:
        failures.append(msg)

firstboot = open(firstboot_path).read()
text = open(yaml_path).read()

if mode == "--sync":
    lines = text.split("\n")
    b = next(i for i, l in enumerate(lines) if l.rstrip().endswith(BEGIN))
    e = next(i for i, l in enumerate(lines) if l.strip() == END)
    indent = lines[b][: len(lines[b]) - len(lines[b].lstrip())]
    body = [(indent + l) if l else "" for l in firstboot.rstrip("\n").split("\n")]
    lines[b + 1 : e] = body
    text = "\n".join(lines)
    open(yaml_path, "w").write(text)
    print(f"✔ firstboot.sh copiato in {os.path.basename(yaml_path)} ({len(body)} righe)")
elif mode:
    sys.exit(f"opzione sconosciuta: {mode}")

doc = yaml.safe_load(text)
check(isinstance(doc, dict) and list(doc) == ["autoinstall"], "YAML valido, unica chiave in cima: autoinstall")
ai = doc["autoinstall"]

schema = json.load(open(schema_path))
try:
    jsonschema.validate(ai, schema)
    check(True, "schema di subiquity (autoinstall-schema.json)")
except jsonschema.ValidationError as e:
    check(False, f"schema di subiquity: {e.message} (in {'/'.join(map(str, e.absolute_path))})")

unknown = sorted(set(ai) - set(schema["properties"]))
check(not unknown, f"nessuna chiave sconosciuta {unknown if unknown else ''}".rstrip())
check(ai.get("version") == 1, "version: 1")
known_sections = set(schema["properties"]) - {"version", "interactive-sections", "early-commands", "late-commands", "error-commands", "reporting", "user-data"}
isec = ai.get("interactive-sections", [])
check(set(isec) <= known_sections, f"interactive-sections valide: {isec}")
check(set(isec) == {"identity", "storage"}, "chiesti solo identity (utente, nome del PC, password) e storage (disco)")
check("identity" not in ai and "user-data" not in ai, "nessun utente/password nel file")
check(not re.search(r"(?i)^\s*(password|passwd|token)\s*:", text, re.M), "nessuna chiave password/token")
check("storage" not in ai, "nessuna configurazione del disco (la decide la pagina interattiva)")

embedded = None
m = re.search(r"<<'FIRSTBOOT_EOF'\n(.*?)\nFIRSTBOOT_EOF\n", "\n".join(c for c in ai["late-commands"] if isinstance(c, str)), re.S)
if m:
    embedded = m.group(1) + "\n"
check(embedded is not None, "firstboot.sh incorporato nei late-commands")
if embedded is not None:
    check(embedded == firstboot, "copia incorporata identica a firstboot.sh (altrimenti: check.sh --sync)")

check("gh auth" not in firstboot and "gh repo" not in firstboot, "firstboot.sh senza login a GitHub (repo pubblica)")
check(re.search(r"https://github\.com/MauroCoda/dotfiles-famiglia\.git", firstboot) is not None, "firstboot.sh clona la repo pubblica via https")
check(ai.get("locale") == "it_CH.UTF-8" and ai.get("timezone") == "Europe/Zurich", "italiano (it_CH) e fuso Europe/Zurich")
r = subprocess.run(["bash", "-n", firstboot_path], capture_output=True, text=True)
check(r.returncode == 0, "bash -n firstboot.sh " + r.stderr.strip())
for i, cmd in enumerate(ai["late-commands"]):
    r = subprocess.run(["sh", "-n", "-c", cmd if isinstance(cmd, str) else " ".join(cmd)], capture_output=True, text=True)
    check(r.returncode == 0, f"sh -n late-command {i + 1} " + r.stderr.strip())

# Prova dei late-commands: /target -> cartella temporanea, curtin finto che registra le chiamate.
target = os.path.join(work, "target")
os.makedirs(os.path.join(target, "usr/local/bin"))
bindir = os.path.join(work, "bin")
os.makedirs(bindir)
calls = os.path.join(work, "curtin-calls")
with open(os.path.join(bindir, "curtin"), "w") as f:
    f.write(f'#!/bin/sh\nprintf "%s\\n" "$*" >> "{calls}"\n')
os.chmod(os.path.join(bindir, "curtin"), 0o755)
env = dict(os.environ, PATH=bindir + ":" + os.environ["PATH"])
ok_run = True
for cmd in ai["late-commands"]:
    cmd = cmd.replace("/target", target)
    ok_run &= subprocess.run(["sh", "-c", cmd], env=env).returncode == 0
check(ok_run, "late-commands eseguiti per prova con sh -c (exit 0)")
installed = os.path.join(target, "usr/local/bin/famiglia-firstboot")
check(os.access(installed, os.X_OK), "/usr/local/bin/famiglia-firstboot creato ed eseguibile")
if os.path.exists(installed):
    check(open(installed).read() == firstboot, "script installato identico a firstboot.sh")
desktop = os.path.join(target, "etc/xdg/autostart/famiglia-firstboot.desktop")
check(os.path.exists(desktop), "/etc/xdg/autostart/famiglia-firstboot.desktop creato")
if os.path.exists(desktop) and subprocess.run(["which", "desktop-file-validate"], capture_output=True).returncode == 0:
    r = subprocess.run(["desktop-file-validate", desktop], capture_output=True, text=True)
    check(r.returncode == 0 and not r.stdout.strip(), "desktop-file-validate " + r.stdout.strip())
if os.path.exists(calls):
    print("  chiamate a curtin in-target:")
    for l in open(calls):
        print("   ", l.rstrip())

print()
if failures:
    sys.exit(f"✘ {len(failures)} controlli falliti")
print("✔ autoinstall.yaml OK")
PY
