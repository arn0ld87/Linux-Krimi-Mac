// Source for the native continuation. The export shares these missions with the Alpine guest.
const home = "/home/azubi";
const approved = "sensor_id\ttemperatur_c\tzeit_utc";
const cleanExport = `${approved}\nOST-14\t22.4\t2026-04-18T00:00:00Z\n`;
const draft = `${approved}\tkunden_ref\tkontakt\nOST-14\t22.4\t2026-04-18T00:00:00Z\tDEMO-07\tprobe@example.invalid\n`;
const permit = "RW-3074 · Margit Ostwind\nNur Messwerte\nErlaubt: sensor_id, temperatur_c, zeit_utc\n";
const history = "kennung\tkonto\taktion\nRW-3074\tmargit\tfreigabe_messwerte\nRW-3074\ttimo\texportvorlage_erweitert\n";
const dispatch = "2026-04-18T00:20:00Z\tEXPORT-07\ttimo\tbereitgestellt\n";
const journal = "2026-04-18T04:21:37+02:00\tRW-1051\tnadia\tloeschlauf_gestartet\n2026-04-18T04:31:44+02:00\tANMELDUNG\tmicha\tkonsole_login\n2026-04-20T10:47:52+02:00\tRW-2122\tnadia\twaechter_eingetragen\n";
const timeline = "2026-04-18T00:20:00Z\tEXPORT-07\ttimo\n2026-04-18T02:21:37Z\tRW-1051\tnadia\n2026-04-18T02:31:44Z\tANMELDUNG\tmicha\n2026-04-20T08:47:52Z\tRW-2122\tnadia\n";
const status = "paket=EXPORT-07\nstatus=bereitgestellt\nkonto=timo\nzeit=2026-04-18T00:20:00Z\nfreigabe=RW-3074\n";
const hash = require("node:crypto").createHash("sha256").update(draft).digest("hex");

function quote(value) {
  return "'" + value.replaceAll("'", "'\\''") + "'";
}

function write(filename, content) {
  const parent = filename.slice(0, filename.lastIndexOf("/"));
  return `mkdir -p ${quote(parent)}; printf %s ${quote(content)} > ${quote(filename)}`;
}

function exact(filename, content) {
  // Compare without loading user-controlled paths into the root shell.
  return `{ file=${quote(filename)}; [ -f "$file" ] && [ ! -L "$file" ] && printf %s ${quote(content)} | cmp -s - "$file"; }`;
}

function answer(id, trackID, title, detail, format, values, hints = []) {
  const script = [
    `a=$(printf '%s' "$ANTWORT" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//' | tr '[:upper:]' '[:lower:]')`,
    `case "$a" in ${values.map(quote).join("|")}) exit 0 ;; *) exit 1 ;; esac`,
  ].join("\n");
  return {id, trackID, title, detail, hints, response: {question: title, format, script}};
}

// The last hint of an evidence or repair step is the full command.
function evidence(id, trackID, title, detail, hints, value) {
  return {id, trackID, title, detail, hints,
    evidence: true, check: exact(`${home}/belege/${id}.txt`, value)};
}

function repair(id, trackID, title, detail, hints, check) {
  return {id, trackID, title, detail, hints, repair: true, check};
}

const roles = {
  timo: ["Timo Kessler", "Systemadministrator"],
  nadia: ["Nadia Brem", "Datenbankverwaltung"],
  margit: ["Margit Ostwind", "Schichtleitung und Freigabe"],
};

// Each episode gives every suspect one statement the evidence can be held against.
function people(statements) {
  return Object.entries(roles).map(([id, [name, role]]) =>
    ({id, name, role, detail: statements[id] ?? "", systemImage: "person.crop.circle"}));
}

function mission({id, key, title, caseTitle, briefing, tracks, steps, files,
  folders = [], desktop, resolution, wrongSuspect, insufficientEvidence, statements = {}, setup = []}) {
  const caseRelative = `faelle/0${id}`;
  const caseRoot = `${home}/${caseRelative}`;
  const episodeSteps = steps.map(({id, trackID, title, detail, hints = []}) =>
    ({id, trackID, title, detail, command: null, hints}));
  const evidenceSpecs = steps.filter(step => step.evidence).map(({id, trackID, title, detail}) =>
    ({id, trackID, title, fileName: `${id}.txt`, requiredFragments: [], forbiddenFragments: [], hint: detail}));
  return {
    episode: {id, key, title, caseTitle, organization: "Rechenwerk Ostwind GmbH", account: "azubi",
      briefing, tracks: tracks.map(([id, title]) => ({id, title, summary: ""})),
      evidenceSpecs, suspects: people(statements), culpritID: "timo", steps: episodeSteps, playable: true},
    desktop: {initialApp: "files", ...desktop, directory: caseRelative},
    steps: episodeSteps,
    setup: ["set -eu", `mkdir -p ${caseRoot}`,
      ...Object.entries(files).map(([name, content]) => write(`${caseRoot}/${name}`, content)),
      ...folders.map(name => `mkdir -p ${caseRoot}/${name}; chown 1000:1000 ${caseRoot}/${name}`),
      ...setup,
    ].join("\n"),
    check: Object.fromEntries(steps.filter(step => step.check).map(step => [step.id, step.check])),
    responses: Object.fromEntries(steps.filter(step => step.response).map(step => [step.id, step.response])),
    repairs: steps.filter(step => step.repair).map(step => step.id),
    sudo: [],
    evidenceIDs: evidenceSpecs.map(e => e.id),
    minimumEvidence: evidenceSpecs.length,
    resolution,
    wrongSuspect,
    insufficientEvidence,
  };
}

module.exports = [
  mission({
    id: 4, key: "falscher-anhang", title: "Der falsche Anhang", caseTitle: "Freigabe und Vorlage",
    briefing: "02:00 Uhr. Die Tür geht auf, und Margit Ostwind steht im Raum, den Mantel über dem Schlafanzug, einen Ausdruck in der Hand. Alex hat sie geweckt. „Das ist meine Freigabe vom April. Ich habe Messwerte freigegeben. Nichts sonst.“ Am Funk räuspert sich Alex. „Micha, du fasst bis zur Übergabe nichts mehr an. Tut mir leid.“\n\n" +
      "Micha rollt wortlos vom Tisch weg und schiebt dir seinen Spickzettel hin. Ab jetzt arbeitest du allein. Vergleiche Margits Freigabe mit dem Entwurf des Exports und sichere den Änderungsverlauf. Verlass dich nicht auf den Dateinamen. Was in einer Tabelle steckt, sagt dir nur ihre Kopfzeile.",
    tracks: [["freigabe", "Freigabe"], ["vorlage", "Vorlage"]],
    files: {"freigabe.txt": permit, "entwurf.tsv": draft, "aenderungen.tsv": history},
    setup: [`install -m 0644 /staffel-missions/freigabe.png ${home}/faelle/04/freigabe.png`],
    desktop: {editor: "entwurf.tsv", photo: "freigabe.png"},
    statements: {
      timo: "Sagt, die Exportvorlage sei seit Jahren dieselbe.",
      nadia: "Sagt, sie liefere nur die Daten. Die Vorlage baue jemand anders.",
      margit: "Sagt, sie habe drei Spalten freigegeben und keine mehr.",
    },
    steps: [
      answer("freigabe-id", "freigabe", "Welche Freigabekennung nennt Margit?",
        "Margits Ausdruck liegt als Bild freigabe.png im Fallordner ~/faelle/04. Öffne es im Bildbetrachter oder lies die gleichwertige Abschrift freigabe.txt. Oben steht die Kennung der Freigabe.",
        "RW- und vier Ziffern", ["rw-3074"], [
          "Der Fallordner ist ~/faelle/04. Mit ls ~/faelle/04 siehst du, was darin liegt.",
          "cat zeigt die Abschrift der Freigabe. Die Kennung beginnt mit RW-.",
          "cat ~/faelle/04/freigabe.txt",
        ]),
      evidence("anhang-kopf", "freigabe", "Kopfzeile sichern",
        "Eine Tabelle als Textdatei hat in der ersten Zeile die Namen ihrer Spalten. head zeigt den Anfang einer Datei, mit -n 1 genau die erste Zeile. Sichere die Kopfzeile des Entwurfs entwurf.tsv als ~/belege/anhang-kopf.txt.", [
          "head zeigt die ersten Zeilen einer Datei. Mit -n gibst du an, wie viele.",
          "head -n 1 und dahinter die Datei ~/faelle/04/entwurf.tsv. Mit > leitest du das Ergebnis in den Beleg um.",
          "head -n 1 ~/faelle/04/entwurf.tsv > ~/belege/anhang-kopf.txt",
        ], draft.split("\n")[0] + "\n"),
      answer("zusatzfelder", "vorlage", "Welche zwei Felder stehen zusätzlich im Entwurf?",
        "Vergleiche die Kopfzeile aus deinem Beleg mit den drei Spalten, die Margit erlaubt hat. Zwei Spalten stehen im Entwurf, die in der Freigabe fehlen. Trag ihre Namen ein.",
        "Zwei Spaltennamen, durch Komma getrennt",
        ["kunden_ref,kontakt", "kontakt,kunden_ref", "kunden_ref, kontakt", "kontakt, kunden_ref"], [
          "Die Freigabe erlaubt sensor_id, temperatur_c und zeit_utc.",
          "cat ~/belege/anhang-kopf.txt zeigt die Spalten des Entwurfs. Alles, was über die drei erlaubten hinausgeht, ist zu viel.",
          "Die zusätzlichen Spalten heißen kunden_ref und kontakt.",
        ]),
      evidence("anhang-audit", "vorlage", "Änderungsverlauf sichern",
        "Die Datei aenderungen.tsv hält fest, wer unter welcher Kennung was getan hat. Zur Freigabekennung gehören zwei Zeilen. Sichere genau diese beiden als ~/belege/anhang-audit.txt.", [
          "grep sucht Zeilen, die einen Text enthalten. Du suchst die Freigabekennung.",
          "Das Zeichen ^ vor dem Suchwort heißt: nur am Zeilenanfang. So bleibt die Kopfzeile draußen.",
          "grep '^RW-3074' ~/faelle/04/aenderungen.tsv > ~/belege/anhang-audit.txt",
        ], history.split("\n").slice(1).join("\n")),
      answer("vorlage-konto", "vorlage", "Wer erweiterte die Exportvorlage?",
        "Lies in deinem Beleg ab, welches Konto die Exportvorlage erweitert hat. Margit liest mit und setzt sich langsam hin.",
        "Kontoname", ["timo"], [
          "cat ~/belege/anhang-audit.txt zeigt beide Zeilen.",
          "Eine Zeile nennt die Freigabe, die andere die Erweiterung der Vorlage. Das Konto steht in der zweiten Spalte.",
          "Das Konto heißt timo.",
        ]),
    ],
    resolution: "Margit hat nur Messwerte freigegeben. Der Änderungsverlauf zeigt, dass Timo danach unter derselben Kennung zwei Felder angehängt hat: die Kundenreferenz und den Kontakt. Margit setzt sich. „Ich habe den Anhang nicht mehr angesehen. Ich habe ihm vertraut.“ Am Funk sagt Alex leise: „Ich auch.“ Als Nächstes prüfst du, was im lokalen Ausgang bereitlag.",
    wrongSuspect: "Diese Person passt nicht zu deinen Belegen. Wer freigibt, hat die Vorlage nicht automatisch verändert. Such das Konto, das der Änderungsverlauf bei der Erweiterung nennt.",
    insufficientEvidence: "Die Begründung trägt noch nicht. Du brauchst beide Belege: die Kopfzeile des Entwurfs und den Änderungsverlauf zur Freigabe.",
  }),
  mission({
    id: 5, key: "letzter-export", title: "Der letzte Export", caseTitle: "Vorschau und Ausgang",
    briefing: "03:10 Uhr. Der Entwurf mit den Kundendaten war kein Versehen. Jemand hat daraus ein Paket gemacht. In der Vorschau sieht der Export sauber aus, drei Spalten, wie freigegeben. Was wirklich zur Abholung bereitlag, steht im Ordner ausgang.\n\n" +
      "Alex meldet sich am Funk und redet lange um etwas herum. „Margit will um sechs einen Bericht. Wenn bis dahin nicht belegt ist, was Michas Konto in der Nacht am Rechner wollte, muss ich ihn suspendieren.“ Micha fängt an, seine Tasse einzupacken. Du sagst ihm, er soll sitzen bleiben.\n\n" +
      "Sichere den Status des Pakets und eine Prüfsumme der Datei. Erst danach verschiebst du sie unverändert in Quarantäne.",
    tracks: [["ausgang", "Lokaler Ausgang"], ["sicherung", "Sicherung"]],
    files: {"vorschau/export-messwerte.tsv": cleanExport, "vorschau/info.txt": "paket=EXPORT-07-PREVIEW\n",
      "ausgang/export-07.tsv": draft, "ausgang/info.txt": status, "ausgang/empfang.txt": "uebergabebeleg=offen\n"},
    folders: ["ausgang", "quarantaene"],
    desktop: {editor: "ausgang/info.txt"},
    statements: {
      timo: "Sagt, er habe nur eine Vorschau erzeugt, nie ein echtes Paket.",
      nadia: "Sagt, den Ordner ausgang habe sie nie geöffnet.",
      margit: "Sagt, ohne ihre Unterschrift gehe kein Paket hinaus.",
    },
    steps: [
      evidence("export-status", "ausgang", "Ausgangsstatus sichern",
        "Im Ordner ~/faelle/05/ausgang liegt info.txt mit dem Status des Pakets: wer es bereitgestellt hat, wann und unter welcher Freigabe. Kopiere die Datei vollständig nach ~/belege/export-status.txt. cp kennst du von der Kaffeekasse: erst die Quelle, dann das Ziel.", [
          "Mit ls ~/faelle/05/ausgang siehst du, was im Ausgang liegt.",
          "cp kopiert eine Datei. Die Quelle ist ~/faelle/05/ausgang/info.txt, das Ziel ~/belege/export-status.txt.",
          "cp ~/faelle/05/ausgang/info.txt ~/belege/export-status.txt",
        ], status),
      answer("export-paket", "ausgang", "Welche Paketkennung liegt im lokalen Ausgang?",
        "Die Vorschau nennt eine Paketkennung, der Ausgang eine andere. Welche liegt wirklich im Ausgang? Sie steht in deinem Beleg hinter paket=.",
        "Paketkennung", ["export-07"], [
          "cat ~/belege/export-status.txt zeigt den Status.",
          "Zum Vergleich: cat ~/faelle/05/vorschau/info.txt zeigt die Kennung der Vorschau.",
          "Die Kennung im Ausgang lautet EXPORT-07.",
        ]),
      answer("uebergabe-status", "ausgang", "Wie lautet der Übergabestatus?",
        "Bereitgestellt heißt nicht abgeholt. Ob jemand das Paket empfangen hat, steht in empfang.txt im Ausgang. Lies den Wert hinter uebergabebeleg= ab.",
        "Wert hinter uebergabebeleg=", ["offen"], [
          "Die Datei liegt unter ~/faelle/05/ausgang/empfang.txt.",
          "cat zeigt ihren Inhalt.",
          "cat ~/faelle/05/ausgang/empfang.txt",
        ]),
      evidence("export-sha256", "sicherung", "Prüfsumme sichern",
        "Bevor du die Datei bewegst, nimmst du ihren Fingerabdruck. sha256sum berechnet aus dem Inhalt eine lange Prüfsumme. Ändert sich auch nur ein Zeichen, ändert sich die Summe. So kannst du später beweisen, dass die Datei in der Quarantäne dieselbe ist. In den Beleg ~/belege/export-sha256.txt gehört nur die Summe, ohne den Dateinamen dahinter.", [
          "sha256sum und dahinter die Datei zeigt Prüfsumme und Dateiname, getrennt durch Leerzeichen.",
          "cut schneidet Spalten aus: cut -d' ' -f1 nimmt alles vor dem ersten Leerzeichen. Mit der Pipe | reichst du die Ausgabe von sha256sum an cut weiter.",
          "sha256sum ~/faelle/05/ausgang/export-07.tsv | cut -d' ' -f1 > ~/belege/export-sha256.txt",
        ], hash + "\n"),
      repair("export-quarantaene", "sicherung", "Export in Quarantäne verschieben",
        "Jetzt verschiebst du export-07.tsv aus dem Ausgang in den Ordner ~/faelle/05/quarantaene. Nur diese eine Datei, und unverändert. Der Dateimanager und das Terminal sind gleichwertig.", [
          "mv verschiebt eine Datei: erst die Quelle, dann das Ziel.",
          "Die Quelle ist ~/faelle/05/ausgang/export-07.tsv, das Ziel der Ordner ~/faelle/05/quarantaene/.",
          "mv ~/faelle/05/ausgang/export-07.tsv ~/faelle/05/quarantaene/",
        ],
        `[ ! -e ${home}/faelle/05/ausgang/export-07.tsv ] && [ ! -L ${home}/faelle/05/ausgang/export-07.tsv ] && [ -f ${home}/faelle/05/vorschau/export-messwerte.tsv ] && ${exact(`${home}/faelle/05/quarantaene/export-07.tsv`, draft)}`),
    ],
    resolution: "Timo hat EXPORT-07 im lokalen Ausgang bereitgestellt, mit Kundenreferenz und Kontakt. Ob jemand das Paket abgeholt hat, ist nicht belegt: Der Übergabebeleg steht auf offen. Die Datei liegt unverändert in Quarantäne, und ihre Prüfsumme beweist es. Micha hat die Tasse wieder ausgepackt. Eine Frage bleibt: Was wollte sein Konto in dieser Nacht am Rechner?",
    wrongSuspect: "Diese Person passt nicht zu deinen Belegen. Such das Konto, das der Status des Pakets hinter konto= nennt.",
    insufficientEvidence: "Die Begründung trägt noch nicht. Du brauchst beide Belege: den Status aus dem Ausgang und die Prüfsumme der Datei.",
  }),
  mission({
    id: 6, key: "zwei-uhren", title: "Zwei Uhren", caseTitle: "Ortszeit und UTC",
    briefing: "04:20 Uhr. Micha redet, ohne dass du gefragt hast. „Ich bin in der Nacht eingeschlafen. Am 18. April. Irgendwann bin ich hochgeschreckt, hab mich angemeldet, hab nichts Auffälliges gesehen und mich wieder abgemeldet. Ich hab es nie gemeldet. Seitdem mach ich jede Nachtschicht selbst.“\n\n" +
      "Wenn das stimmt, lässt es sich belegen. Du hast drei Quellen: den Ausgang, das Journal und Margits Schichteintrag. Das Problem sind die Uhren. Der Ausgang schreibt in UTC, das Journal in Ortszeit mit +02:00. Wer die Zeiten nebeneinanderlegt, ohne umzurechnen, bringt die Reihenfolge durcheinander. Gleiche Minuten allein belegen keinen Zusammenhang.\n\n" +
      "Rechne alles in UTC um und ordne die Ereignisse. Dann siehst du, was vor Michas Anmeldung geschah und was danach.",
    tracks: [["quellen", "Originalzeilen"], ["zeit", "Zeitfolge"]],
    files: {"ausgang.tsv": "zeit\tpaket\tkonto\tereignis\n" + dispatch, "journal.tsv": "zeit\tkennung\tkonto\tereignis\n" + journal,
      "schicht.txt": "2026-04-18T02:20:00+02:00 Margit verlässt den Raum. Keine Aktion zu EXPORT-07.\n",
      "uhren.txt": "Z bedeutet UTC. Bei +02:00 sind zwei Stunden abzuziehen.\nBeispiel: 14:30:00+02:00 entspricht 12:30:00Z.\n"},
    desktop: {initialApp: "editor", editor: "uhren.txt"},
    statements: {
      timo: "Sagt, um die Zeit habe er längst geschlafen.",
      nadia: "Sagt, sie habe erst zwei Tage später am Server gearbeitet.",
      margit: "Sagt, sie habe um 02:20 Uhr den Raum verlassen und nichts angefasst.",
    },
    steps: [
      evidence("zeit-originale", "quellen", "Zeitzeilen sichern",
        "Sichere zuerst die Originalzeilen, bevor du rechnest: die Zeile aus ausgang.tsv und die drei Zeilen aus journal.tsv, jeweils ohne Kopfzeile, in dieser Reihenfolge in ~/belege/zeit-originale.txt. tail zeigt das Ende einer Datei. Mit -n +2 beginnt es bei der zweiten Zeile und lässt so die Kopfzeile weg. Beim zweiten Befehl nimmst du >>, sonst überschreibst du die erste Zeile.", [
          "tail -n +2 und dahinter die Datei gibt alles ab der zweiten Zeile aus.",
          "Erst ~/faelle/06/ausgang.tsv mit > in den Beleg schreiben, dann ~/faelle/06/journal.tsv mit >> anhängen.",
          "tail -n +2 ~/faelle/06/ausgang.tsv > ~/belege/zeit-originale.txt; tail -n +2 ~/faelle/06/journal.tsv >> ~/belege/zeit-originale.txt",
        ], dispatch + journal),
      evidence("zeitfolge", "zeit", "Ereignisse chronologisch ordnen",
        "Jetzt schreibst du zum ersten Mal selbst einen Beleg. Lege ~/belege/zeitfolge.txt an, eine Zeile pro Ereignis: Zeit in UTC, Kennung und Konto, getrennt durch je einen Tabulator, vom ältesten zum jüngsten Ereignis. Zeiten mit Z am Ende sind schon UTC. Bei +02:00 ziehst du zwei Stunden ab und schreibst Z statt des Offsets. Die Datei uhren.txt im Fallordner zeigt ein Beispiel.", [
          "Vier Ereignisse, vier Zeilen. Die Zeit bleibt vollständig mit Datum, zum Beispiel 2026-04-18T02:21:37Z.",
          "Öffne ~/belege/zeitfolge.txt im Editor Mousepad auf dem Linux-Bildschirm. Zwischen den Feldern steht je ein Tabulator, kein Leerzeichen.",
          "Die Reihenfolge lautet: EXPORT-07 von timo, RW-1051 von nadia, ANMELDUNG von micha, RW-2122 von nadia.",
        ], timeline),
      answer("ausgang-konto", "zeit", "Wer stellte das Paket bereit?",
        "Wer hat das Paket bereitgestellt, lange bevor Micha sich angemeldet hat? Trag das Konto ein, das die Ausgangszeile nennt.",
        "Kontoname", ["timo"], [
          "Die erste Zeile deiner Zeitfolge ist die Ausgangszeile.",
          "Das Konto steht im dritten Feld.",
          "Das Konto heißt timo.",
        ]),
    ],
    resolution: "Die Zeitfolge steht. Timo stellte das Paket am 18. April um 00:20 Uhr UTC bereit. Um 02:21 Uhr startete Nadia das Löschskript. Erst um 02:31 Uhr meldete sich Micha an, mehr als zwei Stunden nach dem Export, als die Spur schon geschnitten war. Er konnte nichts mehr sehen. Nadias Wächter stammt vom 20. April.\n\n" +
      "Du drehst den Bildschirm zu Micha. Er liest die vier Zeilen dreimal. „Ich hab es verschlafen“, sagt er. „Aber ich war es nicht.“ Am Funk knackt es. „Micha? Hier ist Alex. Bleib sitzen. Wir machen die Übergabe zusammen.“",
    wrongSuspect: "Diese Person passt nicht zu deinen Belegen. Wer sich nachts anmeldet oder den Raum verlässt, hat noch kein Paket bereitgestellt. Such das Konto, das die Ausgangszeile nennt.",
    insufficientEvidence: "Die Begründung trägt noch nicht. Du brauchst beide Belege: die Originalzeilen und deine Zeitfolge in UTC.",
  }),
  mission({
    id: 7, key: "uebergabe", title: "Die Übergabe", caseTitle: "Staffelfinale",
    briefing: "05:30 Uhr. Draußen wird es hell. In einer halben Stunde beginnt die Frühschicht, und Margit will eine Akte, in der nur steht, was belegt ist. Timos Fernzugang ist gesperrt. Nadia ist vor zehn Minuten ins Haus gekommen und will mit Margit sprechen.\n\n" +
      "Zwei Dinge fehlen noch. Erstens muss der Betrieb weiterlaufen: Im Testausgang darf nur liegen, was Margit freigegeben hat. Zweitens die Übergabe selbst: vier Fragen, vier Antworten, jede mit einem Beleg aus dieser Nacht. Micha sitzt neben dir. Diesmal hilft er nicht. Diesmal schaut er zu, wie du es allein machst.",
    tracks: [["pruefung", "Funktionsprüfung"], ["akten", "Fallakte"]],
    files: {"freigabe/spalten.txt": "sensor_id\ntemperatur_c\nzeit_utc\n", "freigabe/messwerte.tsv": cleanExport,
      "vorlagen/uebergabe.md": "# Übergabe\n- Exportverantwortung\n- Start des Löschskripts\n- Externer Empfang\n- Freigabestatus\n",
      "vorlagen/fallakte.txt": "RW-3074: Timo erweiterte die Vorlage. Margit gab nur Messwerte frei.\nEXPORT-07: Timo stellte das Paket lokal bereit. Empfang offen.\nRW-1051: Nadia startete das Löschskript.\n"},
    folders: ["betrieb/testausgang"],
    desktop: {editor: "vorlagen/uebergabe.md"},
    statements: {
      timo: "Ist seit 05:10 Uhr nicht mehr erreichbar. Sein Fernzugang ist gesperrt.",
      nadia: "Sagt, sie wolle aussagen.",
      margit: "Wartet auf deine Akte.",
    },
    steps: [
      repair("finale-testlauf", "pruefung", "Freigegebene Datei bereitstellen",
        "Lege die freigegebene Datei messwerte.tsv aus ~/faelle/07/freigabe unverändert in den Ordner ~/faelle/07/betrieb/testausgang. Nur diese eine Datei.", [
          "cp kopiert eine Datei: erst die Quelle, dann das Ziel.",
          "Die Quelle ist ~/faelle/07/freigabe/messwerte.tsv, das Ziel der Ordner ~/faelle/07/betrieb/testausgang/.",
          "cp ~/faelle/07/freigabe/messwerte.tsv ~/faelle/07/betrieb/testausgang/",
        ],
        exact(`${home}/faelle/07/betrieb/testausgang/messwerte.tsv`, cleanExport)),
      evidence("finale-pruefung", "pruefung", "Geprüfte Spalten sichern",
        "Beweise, dass im Testausgang wirklich nur die drei freigegebenen Spalten liegen. Sichere die Kopfzeile der bereitgestellten Datei als ~/belege/finale-pruefung.txt. Das hast du in Folge 4 schon einmal gemacht.", [
          "head -n 1 zeigt die erste Zeile einer Datei.",
          "Die Datei ist ~/faelle/07/betrieb/testausgang/messwerte.tsv. Leite das Ergebnis mit > in den Beleg um.",
          "head -n 1 ~/faelle/07/betrieb/testausgang/messwerte.tsv > ~/belege/finale-pruefung.txt",
        ], approved + "\n"),
      evidence("finale-fallakte", "akten", "Fallakte zur Übergabe sichern",
        "In ~/faelle/07/vorlagen liegt die Zusammenfassung fallakte.txt. Lies sie mit cat und vergleiche sie mit dem, was du in dieser Nacht selbst belegt hast. Dann kopiere sie als ~/belege/finale-fallakte.txt in deine Akte.", [
          "cat ~/faelle/07/vorlagen/fallakte.txt zeigt die drei Zeilen der Zusammenfassung.",
          "cp kopiert die Datei. Das Ziel ist ~/belege/finale-fallakte.txt.",
          "cp ~/faelle/07/vorlagen/fallakte.txt ~/belege/finale-fallakte.txt",
        ],
        "RW-3074: Timo erweiterte die Vorlage. Margit gab nur Messwerte frei.\nEXPORT-07: Timo stellte das Paket lokal bereit. Empfang offen.\nRW-1051: Nadia startete das Löschskript.\n"),
      answer("schluss-export", "akten", "Wer änderte die Vorlage und stellte das Paket bereit?",
        "Margits erste Frage. Du kennst die Antwort aus der Freigabe in Folge 4 und dem Ausgang in Folge 5.",
        "Kontoname", ["timo"], [
          "Der Änderungsverlauf nannte ein Konto bei der Erweiterung der Vorlage, der Status im Ausgang dasselbe.",
          "In der Fallakte steht es in den Zeilen zu RW-3074 und EXPORT-07.",
          "Das Konto heißt timo.",
        ]),
      answer("schluss-loeschlauf", "akten", "Wer startete das Löschskript?",
        "Margits zweite Frage. Die Antwort steht in den fehlenden Logzeilen aus Folge 3 und in deiner Zeitfolge aus Folge 6.",
        "Kontoname", ["nadia"], [
          "Die Kennung des Löschskripts war RW-1051.",
          "In der Fallakte steht es in der Zeile zu RW-1051.",
          "Das Konto heißt nadia.",
        ]),
      answer("schluss-empfang", "akten", "Welchen Status hat ein externer Empfang?",
        "Margits dritte Frage ist die unangenehmste: Sind die Daten draußen? Antworte nur mit dem, was belegt ist. Bereitgestellt heißt nicht empfangen.",
        "Status in einem Wort", ["unbelegt"], [
          "Der Übergabebeleg in Folge 5 stand auf offen.",
          "Es gibt keinen Beleg für einen Empfang und keinen dagegen.",
          "Die Antwort lautet unbelegt.",
        ]),
      answer("schluss-testlauf", "akten", "Welche Daten sind für den Testlauf freigegeben?",
        "Margits letzte Frage: Was läuft ab heute? Antworte mit dem, was im Testausgang liegt.",
        "freigegebene_messwerte oder freigegebene Messwerte", ["freigegebene_messwerte", "freigegebene messwerte"], [
          "Im Testausgang liegt nur messwerte.tsv mit drei Spalten.",
          "Es sind genau die Daten, die Margit freigegeben hat.",
          "Die Antwort lautet freigegebene Messwerte.",
        ]),
    ],
    resolution: "Margit liest die Akte von vorn bis hinten. Timo hat die Vorlage erweitert und das Paket bereitgestellt. Nadia hat die Spur gelöscht. Sie sagt es Margit selbst: Timo hatte die Regel auf ihren Namen eingespielt, und sie hatte Angst, dass ihr niemand glaubt. Ob die Daten das Haus verlassen haben, kann niemand belegen. Das steht jetzt so in der Akte, als offene Frage. Im Testausgang liegen ausschließlich die freigegebenen Messwerte.\n\n" +
      "Margit klappt die Mappe zu. „Wer hat das zusammengetragen?“ Micha zeigt auf dich. Dann schläft er ein, zum ersten Mal in dieser Nacht mit gutem Grund. Du legst ihm seine Jacke über. Am Funk knackt es. „Gute Arbeit“, sagt Alex. „Euch beiden.“",
    wrongSuspect: "Diese Person passt nicht zu deinen Belegen. Gefragt ist, wer die Vorlage änderte und das Paket bereitstellte, nicht wer die Spur löschte.",
    insufficientEvidence: "Die Begründung trägt noch nicht. Du brauchst beide Belege: die geprüften Spalten und die Fallakte.",
  }),
];
