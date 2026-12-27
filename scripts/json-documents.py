#!/usr/bin/env python3
"""Make the documents of test/data/json-read.txt from test/data/json-written.txt.

Each document is a written value with a piece of it replaced: a field that is
absent, null, of another type or too large, a field twice, an unknown field
with any text, white space, cut or trailing text. The results are left as "?", for Haskoin.Store.JsonRecordSpec to
fill in: its header describes the files.

Usage: scripts/json-documents.py (in the folder of the package)
"""

import json
import re

WRITTEN = "test/data/json-written.txt"
READ = "test/data/json-read.txt"
DECODER = json.JSONDecoder()
HEXADECIMAL = re.compile('"([0-9a-f]{2})+"')

# The values that documents are made from. A kind that is not here has its first.
BASES = {
    "BlockRef": ["block", "mempool"],
    "BinfoBlocks": ["empty"],
    "BinfoBlocks-parts": ["empty"],
    "BinfoUnspents": ["empty"],
    "BinfoMempool": ["empty"],
    "BinfoBlock-parts": ["no-transactions"],
    "SerialList-Transaction": ["empty"],
    "Except": ["user", "not-found", "conflict"],
    "Event": ["block", "tx"],
    "Published": ["plain", "message", "checked"],
    "NodeHealth": ["following", "stopped", "checking"],
    "FleetHealth": ["one", "other"],
    "PriceService": ["up", "not-asked", "down-never"],
    "DbStats": ["one", "none"],
    "StoreInput": ["spend", "coinbase", "coinbase-witness", "script-mutable"],
    "Unspent": ["one", "script-mutable"],
    "BinfoTxId": ["hash", "index"],
    "BinfoBalance": ["address", "xpub"],
    "BinfoRawAddr": ["small", "xpub"],
    "BinfoUnspent": ["one", "xpub"],
    "BinfoTx": ["small", "balance", "mempool"],
    "BinfoTxOutput": ["one", "xpub"],
    "EventCommand": ["watch", "filterload", "filteradd", "filterclear", "watch-xpub-DeriveNormal"],
}
# Fields whose own fields are changed too, not being a kind of their own.
INSIDE = {
    ("XPubSummary", "balance"),
    ("XPubSummary", "indices"),
    ("NodeHealth", "checking"),
}
# Kinds that get every form of white space and of trailing text.
THOROUGH = {"BlockRef", "Balance", "GenericResult-Text", "SerialList-BlockRef", "TxHash", "Published"}
# Kinds that read their fields as another kind does: only these are changed.
FEW = {
    "BinfoBlock-head": {"hash"},
    "BinfoBlock-parts": {"next_block", "tx"},
    "BinfoBlocks-parts": {"blocks"},
    "BinfoBlocks": {"blocks"},
    "BinfoTx-legacy": {"out"},
    "BinfoTxInput-legacy": {"prev_out"},
    "BinfoTxOutput-legacy": {"addr"},
    "BinfoBalance-legacy": {"address"},
    "Except-codec": {"message"},
}
# On the second network, the fields whose text or presence depends on it.
OF_NETWORK = {"address", "addresses", "addr", "xpub", "token", "weight", "category", "m", "pkscript"}

# Numbers and texts in every form, for one field of each type.
NUMBERS = (
    "0 -0 -0.0 00 01 +1 1. .5 1.0 1.50 0.5 1e3 1E3 1E+3 1e-3 1e0 10e-1 1000e-3 1e19 1e20 1E400 -1E400 1E-400"
    " 1e1025 1e1000000000 1e-1000000000 1e99999999999999999999 0e1000000000 1e 1e+ - 0x1 1_000 -1 127 255 256"
    " 65535 65536 4294967295 4294967296 9223372036854775807 9223372036854775808 -9223372036854775808"
    " -9223372036854775809 18446744073709551615 18446744073709551616 9007199254740993 0.1 0.30000000000000004"
    " 123456789.123456789123456789 5e-324 2e-324 1.7976931348623157e308 1.7976931348623159e308"
    ' NaN Infinity -Infinity "NaN" "Infinity" "-Infinity" "+inf" "-inf" "1" true null [1] {}'
).split(" ")
STRINGS = [
    r'""',
    r'"\u0041"',
    r'"\"\\\/\b\f\n\r\t"',
    r'"\u00e9\u00E9"',
    r'"\ud83d\ude00"',
    r'"\ud83d"',
    r'"\ude00"',
    r'"\ud83dx"',
    r'"\ud83d\u0041"',
    r'"\ude00\ud83d"',
    r'"\u0000"',
    r'"\u12"',
    r'"\u12g4"',
    r'"\x41"',
    r'"\U0041"',
    r'"\'"',
    '"\\"',
    '"%01"',
    '"%09"',
    '"%0a"',
    '"%00"',
    '"%7f"',
    '"é 😀"',
    '"%ff"',
    '"%c3"',
    '"%c0%80"',
    '"%ed%a0%80"',
    '"%f4%90%80%80"',
    '"%f0%9f%98"',
    "'a'",
    "a",
    "1",
    "true",
    "null",
    "[]",
    '["a"]',
]
MATRIX = {
    ("BlockRef", "height"): NUMBERS,
    ("BlockRef", "mempool"): NUMBERS,
    ("BlocksHealth", "age"): NUMBERS,
    ("BlocksHealth", "max-age"): NUMBERS,
    ("BlockData", "work"): NUMBERS,
    ("BinfoSymbol", "conversion"): NUMBERS,
    ("BinfoTxOutput", "type"): NUMBERS,
    ("GenericResult-Text", "result"): STRINGS,
    ("Except", "message"): STRINGS
    + ["1.50", "1e3", "1E30", '{"b":1,"a":[null,"%e2%82%ac"]}'],
    ("BinfoTx", "relayed_by"): STRINGS,
    ("Balance", "address"): STRINGS,
}
# Texts that are not JSON, or that a reader could trip over, where nobody reads the value.
UNREAD = [
    r'"\ud83d"', r'"\ude00\ud83d"', r'"\x41"', r'"\u12"', '"%01"', '"%ff"', '"%c0%80"', '"%ed%a0%80"', "01", "1.", "-",
    "1e1000000000", "-1e-1000000000", "9" * 400, "1 2", "tru", "truex", "NaN", "", "[1,]", "[1 2]", "[01]", '{"a":1,}',
    '{"a"}', '{"a":}', '{"a" 1}', "{,}", "{1:2}", '{"a":{"b":["%01"]}}', r'{"\ud83d":1}', '{"a":1,"a":2}', "[}",
    "[" * 200 + "]" * 200, '{"a":' * 200 + "1" + "}" * 200, "[" * 200,
]
# Fields that their readers leave out.
IGNORED = {
    ("BlockData", "hash"), ("BlocksHealth", "lag"), ("Check", "ok"), ("Health", "ok"), ("StoreOutput", "spent"),
    ("StoreOutput", "token"), ("StoreInput", "token"), ("Unspent", "token"),
}
# A field that is there twice, for one that may be absent.
TWICE = {
    ("BinfoTx", "rbf"): ['"rbf":true,"rbf":false', '"rbf":false,"rbf":true', '"rbf":null,"rbf":true',
                         '"rbf":true,"rbf":null'],
}
# Texts that a field takes in place of its own.
TEXTS = {
    ("Except", "error"): ["string-error", "key-exposure", "server-timeout", "new-error", "", "User-Error",
                          "request-too-large", "behind-fleet", "server-busy", "multiple-tx-index"],
    ("Event", "type"): ["tx", "block", "new", "Block", ""],
    ("EventCommand", "type"): ["unwatch", "watch", "filteradd", "filterclear", "all", "none", "new"],
    ("EventCommand", "derive"): ["compat", "segwit", "taproot", "normal", "Segwit", ""],
    ("Check", "type"): ["service", "node", "prices", "new", ""],
    ("ServiceHealth", "time"): [
        "2024-04-20T00:09:27.5Z", "2024-04-20T00:09:27+00:00", "2024-04-20T01:09:27+01:00", "2024-04-20 00:09:27Z",
        "2024-04-20T00:09Z", "2024-04-20", "2024-02-30T00:00:00Z", "2024-04-20T23:59:60Z", "2024-04-20T24:00:00Z",
        "1969-12-31T23:59:59Z", "10000-01-01T00:00:00Z", "2024-04-20T00:09:27", "2024-04-20t00:09:27z",
        "2024-04-20T00:09:27.999999999999Z", "-0001-01-01T00:00:00Z"],
    ("BinfoXPubPath", "path"): ["M", "m/0", "M/0'", "0/5", "M/", "M/2147483647", "M/2147483648", "/0", ""],
    ("PreparationHealth", "phase"): ["starting", "waiting-for-node", "new"],
    ("DbFile", "kind"): ["run", "new"],
    ("TokenBalance", "confirmed"): ["0", "9223372036854775807", "9223372036854775808", "18446744073709551615",
                                    "18446744073709551616", "-1", "01", "+1", " 1", "1.0", "1e3", ""],
    ("TokenBalance", "received"): ["9223372036854775808", "18446744073709551615", "18446744073709551616"],
}
# Whole documents, by the value that names their kind.
WHOLE = {
    "BlockRef/block": [
        '{"height":1,"position":2,"mempool":3}', '{"mempool":3,"height":1}', '{"height":1,"mempool":3}'],
    "TxRef/block": ['{"txid":"' + "0" * 64 + '","block":{"mempool":1,"x":2}}'],
    "PriceService/up": [
        '{"asked":true}', '{"asked":true,"up":true}', '{"asked":true,"up":true,"success-age":null}',
        '{"asked":true,"up":false}', '{"asked":true,"success-age":1}', '{"asked":false,"up":null}',
        '{"asked":false,"success-age":null}', '{"asked":false,"up":false}',
        '{"asked":true,"up":null,"success-age":1}'],
    "Except/user": [
        '{"error":"new"}', '{"error":"new","message":""}', '{"error":"new","message":null}',
        '{"error":"new","message":{"b":1,"a":"x"}}', '{"error":"multiple-tx-index","message":"x"}',
        '{"error":"multiple-tx-index","txids":[]}', '{"error":1,"message":"x"}', '{"error":null}', '{"message":"x"}'],
    "Check/service": [
        '{"type":"service","ok":false,"degraded":true,"text":"","data":{"version":"","net":"","time":0}}',
        '{"type":"fleet","ok":true,"degraded":false,"text":"","data":{"z":1.0,"b":1e3,"a":[{"d":1,"c":2}],"b":2}}',
        '{"type":"fleet","ok":true,"degraded":false,"text":"","data":null}',
        '{"type":"fleet","ok":true,"degraded":false,"text":"",'
        '"data":{"new":1,"rebuilding":true,"keeper":false,"conflict":true,"behind":false,"generation":"3f"}}',
        '{"type":"new","ok":true,"degraded":false,"text":"","data":{"n":1E400,"m":1e1025,"s":"\\u00e9\\/"}}',
        '{"type":"new","ok":true,"degraded":false,"text":""}'],
    "Health/small": ['{"ok":false,"degraded":true,"text":"","checks":[]}', '{"text":"","checks":[]}'],
    "EventCommand.btc/watch": [
        '{"type":"watch"}', '{"type":"watch","xpub":null,"addresses":[]}', '{"type":"watch","xpub":1,"addresses":[]}',
        '{"type":"watch","addresses":[null]}', '{"type":"filterclear","addresses":1}', '{"type":"all","x":1}'],
    "EventCommand.btc/filterload": [
        '{"type":"filterload","filter":"00","functions":51,"tweak":0,"flags":0}',
        '{"type":"filterload","filter":"00","functions":50,"tweak":0,"flags":3}',
        '{"type":"filterload","filter":"00","functions":50,"tweak":0,"flags":256}'],
    "BinfoTxId/hash": [
        "1.0", "1e3", "-1", "0.5", "1E400", '"1"', '"00"', "18446744073709551615", "18446744073709551616"],
    "GenericResult-NullableBoolean/true": ['{"result":0}', '{"result":"true"}', '{"result":[]}', "true", "null"],
    "ApiError-400/bad": ['{"error":"new","message":"m"}', '{"error":null}', '{"error":1}', '{"message":"m"}'],
    "ApiError-405/two": ['{"error":"method-not-allowed"}', '{"error":"method-not-allowed","allow":"GET"}',
                         '{"error":"method-not-allowed","allow":[1]}', '{"error":"new"}'],
    "ApiError-409/conflict": ['{"error":"method-not-allowed","message":"m"}'],
    "ApiError-429/busy": ['{"error":"server-busy","message":1}', '{"error":"server-error"}', '{"error":"new"}'],
    "ApiError-500/server": ['{"error":"server-busy"}', '{"error":"key-exposure"}'],
    "ApiError-503/wallet": ['{"error":"behind-fleet"}', '{"error":"server-busy"}'],
    "DsProof/small": ["1", '"a"', "null", "[]", "{}", '{"a":1,"a":2}', '{"b":1.0,"a":1E400}', "[" * 40 + "]" * 40],
    "DsProofIds/two": ['["a"]', "[null]", "[1]", "{}", '["a",]', '["a" "b"]', "[,]", '[["a"]]'],
    "Events-lines/two": [
        "", "%0a", "%0a%0a", '{"type":"block","id":"' + "0" * 64 + '"}', '{"type":"tx","id":"' + "0" * 64 + '"}%0d%0a',
        '{"type":"new"}%0a', "x%0a",
        '{"type":"tx","id":"' + "0" * 64 + '"}%0a%0a{"type":"tx","id":"' + "1" * 64 + '"}',
        '{"type":"tx",%0a"id":"' + "0" * 64 + '"}'],
}


def unescaped(t):
    return re.sub(r"(?:%[0-9a-f]{2})+", lambda m: bytes.fromhex(m[0].replace("%", "")).decode(), t)


def escaped(t):
    return re.sub(r"[\x00-\x1f\x7f%]", lambda m: "%%%02x" % ord(m[0]), t)


def members(doc, start):
    """The fields of the object at start: name, start of its name, start and end of its value."""
    out, at = [], start + 1
    while doc[at] != "}":
        if doc[at] == ",":
            at += 1
        name, colon = DECODER.raw_decode(doc, at)
        _, end = DECODER.raw_decode(doc, colon + 1)
        out.append((name, at, colon + 1, end))
        at = end
    return out


class Documents:
    def __init__(self, base, doc):
        self.base, self.doc, self.places = base, doc, {}

    def replace(self, start, end, text):
        """The value with a text, escaped already, from start to end."""
        front, back = start, end
        while front == back or self.doc.find(self.doc[front:back]) != self.doc.rfind(self.doc[front:back]):
            if front > 0 and (front > start - 4 or back == len(self.doc)):
                front -= 1
            else:
                back += 1
        texts = self.places.setdefault((front, back), [])
        whole = escaped(self.doc[front:start]) + text + escaped(self.doc[end:back])
        if whole not in texts:
            texts.append(whole)

    def lines(self, whole):
        yield self.base
        for (front, back), texts in self.places.items():
            yield "\t" + escaped(self.doc[front:back])
            yield from ("\t\t" + t + "\t?" for t in texts)
        if whole:
            yield "\t"
            yield from ("\t\t" + t + "\t?" for t in whole)


def values_for(doc, start, end):
    """Texts in the place of a value, by its type."""
    old = doc[start:end]
    value = json.loads(old)
    if isinstance(value, bool):
        return ["null", "1", '"true"', "false" if value else "true"]
    if isinstance(value, (int, float)):
        return ["null", '"1"', "1.0", "-1", "0.5", "2147483648", "-2147483649", "4294967296", "9223372036854775808",
                "-9223372036854775809", "18446744073709551616"]
    if value is None:
        return ["0", '"00"', "{}"]
    if isinstance(value, list):
        return ["null", "{}", "[null]", "[]"]
    if isinstance(value, dict):
        return ["null", "[]", "{}"]
    return ["null", "1"] + (['""'] if value else [])


def inside(out, start, end):
    """Pieces of a text changed: an escape, and what a text in hexadecimal may not have, or may."""
    old = out.doc[start:end]
    first, last = start + 1, end - 2
    if len(old) < 3 or old[1] == "\\":
        return
    out.replace(first, first + 1, "\\u%04x" % ord(old[1]))
    if HEXADECIMAL.fullmatch(old):
        out.replace(last, last + 1, "")
        out.replace(last, last + 1, "g")
        out.replace(last + 1, last + 1, "00")
        letter = re.search("[a-f]", old)
        if letter:
            out.replace(start + letter.start(), start + letter.end(), letter[0].upper())


def element(out, start, end):
    """The first element of a list of numbers or texts changed as a field is, and a comma after the last one."""
    doc = out.doc
    if doc[start] != "[" or doc[start + 1] in "]{[":
        return
    _, stop = DECODER.raw_decode(doc, start + 1)
    for t in values_for(doc, start + 1, stop):
        out.replace(start + 1, stop, t)
    if doc[start + 1] == '"':
        inside(out, start + 1, stop)
    out.replace(end - 1, end - 1, ",")


def field(out, kind, name, at, start, end, twice):
    """One field changed in every way that its type has, and if asked for, there twice and beside a new one."""
    doc = out.doc
    before = "," if doc[at - 1] == "," and doc[end] != "," else ""
    after = "," if doc[end] == "," else ""

    def put(text):
        out.replace(at - len(before), end + len(after), before + text + after if text else "")

    put("")
    key = doc[at:start]
    texts = values_for(doc, start, end)
    texts += ['"%s"' % t for t in TEXTS.get((kind, name), [])] + MATRIX.get((kind, name), [])
    for t in texts:
        put(key + t)
    if (kind, name) in IGNORED:
        for t in UNREAD:
            put(key + t)
    for t in TWICE.get((kind, name), []):
        put(t)
    if doc[start] == '"':
        inside(out, start, end)
    element(out, start, end)
    if twice:
        old = escaped(doc[start:end])
        put(key + "null," + key + old)
        put(key + old + "," + key + "null")
        put(key[:1] + "\\u%04x" % ord(name[0]) + key[2:] + old)
        put(" %09" + key[:-1] + " %0d%0a: " + old + " ")
        put(key + old + ',"new":[{"a":1}]')
        put(key + old + ',"new":[1,]')
        put(key + old + ",")
        if kind in THOROUGH:
            for t in UNREAD + (STRINGS + NUMBERS if kind == "BlockRef" else []):
                put(key + old + ',"new":' + t)
            for t in STRINGS:
                put(key + old + "," + t + ":1")


def documents(name, doc, done):
    kind, _ = name.split("/")
    plain, _, network = kind.partition(".")
    out = Documents(name, doc)
    size = len(doc)
    if doc.startswith("{"):
        fields = members(doc, 0)
        shortest = min((end - start, i) for i, (_, _, start, end) in enumerate(fields))[1]
        for i, (key, at, start, end) in enumerate(fields):
            if (key, doc[start:end]) in done or key not in FEW.get(plain, {key}):
                continue
            if network == "bch" and plain not in FEW and key not in OF_NETWORK:
                continue
            done.add((key, doc[start:end]))
            field(out, plain, key, at, start, end, i == shortest)
            if (plain, key) in INSIDE and doc[start] == "{":
                for key2, at2, start2, end2 in members(doc, start):
                    field(out, plain, key2, at2, start2, end2, False)
    elif doc.startswith("[") and size > 2:
        _, first = DECODER.raw_decode(doc, 1)
        out.replace(1, 1, "null,")
        out.replace(1, first, "null")
        out.replace(first, first, ",")
    elif doc.startswith('"') and network != "bch":
        for t in values_for(doc, 0, size) + ['"new"']:
            out.replace(0, size, t)
        inside(out, 0, size)
    whole = ["null"]
    if network != "bch":
        out.replace(size, size, " x")
        out.replace(size - 1, size, "")
        whole = ["", "null", "[]" if doc.startswith("{") else "{}"]
        if plain in THOROUGH:
            for t in ["%00", " %09%0a%0d ", "%0b", "{}", ","]:
                out.replace(size, size, t)
            out.replace(0, 0, "%09 %0a")
            out.replace(0, 0, "%ef%bb%bf")
            whole += [" ", "1", '""']
        if doc.startswith("{") and size < 700 and plain not in FEW:
            parts = [doc[at:end] for _, at, _, end in members(doc, 0)]
            whole.append(escaped("{" + ",".join(reversed(parts)) + "}"))
    whole = list(dict.fromkeys(whole + WHOLE.get(name, [])))
    return out.lines(whole)


def main():
    written = {}
    with open(WRITTEN, encoding="utf-8", newline="\n") as f:
        for line in f.read().split("\n")[:-1]:
            name, value, *_ = line.split("\t")
            kind, case = name.split("/")
            written.setdefault(kind, {})[case] = unescaped(value)
    with open(READ, "w", encoding="utf-8", newline="\n") as f:
        for kind, cases in written.items():
            done = set()
            for case in BASES.get(kind.partition(".")[0], [next(iter(cases))]):
                if case in cases:
                    for line in documents(f"{kind}/{case}", cases[case], done):
                        f.write(line + "\n")


if __name__ == "__main__":
    main()
