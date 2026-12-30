#!/usr/bin/env python3
"""数学・情報・ビジネスなどの用語を集め、SKKモード用とMozc用の辞書を作る。

使い方: Scripts/build-terms.py <作業用ディレクトリ>
作業用ディレクトリに次のファイルを置いておく。
  JMdict_e.gz                 http://ftp.edrdg.org/pub/Nihongo/JMdict_e.gz
  mozcdic-ut-jawiki.txt.bz2   https://github.com/utuhiro78/mozcdic-ut-jawiki （記事名の読み）
  jawiki-latest-{categorylinks,linktarget,page}.sql.gz   https://dumps.wikimedia.org/jawiki/latest/
  SKK-JISYO.L                 https://github.com/skk-dev/dict
  mozc/                       Scripts/build-mozc.shが取得したMozc

JMdictでは分野の印を、Wikipediaでは分野のカテゴリをたどって用語を選ぶ。
できた辞書は両者のライセンス（CC BY-SA 4.0）に従う。
"""
import bz2, collections, gzip, json, re, sys
import xml.etree.ElementTree as ET
from pathlib import Path

work = Path(sys.argv[1])
repo = Path(__file__).resolve().parent.parent

JMDICT_FIELDS = set(
    "math stat logic geom comp internet telec bus finc econ stockm law "
    "physics chem engr elec electr mech biol biochem genet astron med anat physiol pharm psych".split()
)
# 値は、下位のカテゴリを何段たどるか。ビジネスは広がりやすいので浅くする。
CATEGORIES = dict.fromkeys("""
代数学 解析学 幾何学 位相幾何学 数論 圏論 離散数学 グラフ理論 集合論 数理論理学 確率論 統計学 応用数学 数学の概念 数学基礎論 線型代数学 数値解析 最適化
計算機科学 アルゴリズム データ構造 計算理論 機械学習 人工知能 ソフトウェア工学 プログラミング データベース理論 コンピュータネットワーク
コンピュータセキュリティ 暗号技術 情報理論 コンピュータアーキテクチャ 自然言語処理 コンピュータグラフィックス 並列コンピューティング クラウドコンピューティング 通信プロトコル
""".split(), 2) | dict.fromkeys("""
ビジネス 経営学 会計 簿記 財務管理 財務分析 金融 金融市場 投資 マーケティング 経済学 ミクロ経済学 マクロ経済学 労務管理 人事労務管理 プロジェクトマネジメント
生産工学 金融派生商品 商法 会社法 経営戦略 保険 税制
""".split(), 1)
# 用語ではなく、人・組織・製品・作品などを集めたカテゴリ。
SKIPPED_CATEGORY = re.compile(
    r"人物|学者|者$|家$|人$|企業|会社|銀行$|大学|研究所|研究機関|学会|団体|組織|機関$|ゲーム|作品|書籍|雑誌|文献|論文|著作|漫画|映画|番組|歴史|史$|賞|スタブ|テンプレート"
    r"|各国|国の|日本の|アメリカ|イギリス|中国|ドイツ|フランス|インド|韓国|ヨーロッパ|ロシア|都道府県|ソフトウェア$|ソフト$|製品|ブランド|ウェブサイト|サービス|アプリ"
    r"|Microsoft|Google|Apple|IBM|Amazon|事件|不祥事|恐慌|危機|画像|一覧|年代|世紀|\d{4}年|サイト|機種|紙幣|硬貨|通貨|店|商品$|鉄道|軍|宗教|キャラクター|イベント|会議|コンテスト"
    r"|曲|アルバム|フィクション|広告代理|コマーシャル|ウィキ|教育|検定|資格|試験|学校|財団|基金|取引所|組合|建築|倒産|ディストリビューション|ファイル|プログラミング言語$|言語処理系|オペレーティングシステム|ハードウェア|マルウェア|プロセッサ|競技|選手|パズル|数学記号|文字"
)
# これらのカテゴリにも入っている記事は、用語ではなく固有のものとみなす。
PROPER_CATEGORY = re.compile(
    r"人物|年生$|年没$|学者|実業家|企業|会社|の銀行|年設立|年設置|年廃止|大学|団体|組織|機関$|作品|ゲーム|楽曲|アルバム|シングル|書籍|雑誌|の本$|番組|映画|漫画|アニメ|小説|製品|ブランド"
    r"|ウェブサイト|フリーソフト|オープンソース|ソフトウェア$|アプリ|年代の|年の|^\d{4}年|日本の道路|の建築|地理|の村|の町|市$|湖|事件|曖昧さ回避|整数$|キャラクター|商標|Microsoft|Google|Apple"
)
KANA = re.compile(r"[ぁ-ゖー]{2,24}")
KANJI = re.compile(r"[一-龥々]")


def hiragana(text):
    return "".join(chr(ord(c) - 0x60) if "ァ" <= c <= "ヶ" else c for c in text)


def katakana(text):
    return "".join(chr(ord(c) + 0x60) if "ぁ" <= c <= "ゖ" else c for c in text)


def jmdict_terms():
    source = gzip.open(work / "JMdict_e.gz", "rt", encoding="utf-8").read()
    source = re.sub(r"<!DOCTYPE.*?\]>", "", source, flags=re.S)
    source = re.sub(r"&(?!amp;|lt;|gt;|quot;|apos;)([\w-]+);", r"\1", source)
    for entry in ET.fromstring(source):
        if not JMDICT_FIELDS & {x.text for x in entry.iter("field")}:
            continue
        if not any(x.text == "n" or x.text.startswith("n-") for x in entry.iter("pos")):
            continue
        for reading in entry.findall("r_ele"):
            if {x.text for x in reading.findall("re_inf")} & {"ok", "ik", "sk", "rk"}:
                continue
            restriction = {x.text for x in reading.findall("re_restr")}
            kana = reading.find("reb").text
            words = [
                k.find("keb").text for k in entry.findall("k_ele")
                if not {x.text for x in k.findall("ke_inf")} & {"oK", "iK", "sK", "rK", "ateji"}
            ]
            if reading.find("re_nokanji") is not None or not words:
                yield hiragana(kana).replace("・", ""), kana.replace("・", "")
                continue
            for word in words:
                if not restriction or word in restriction:
                    yield hiragana(kana).replace("・", ""), word


def sql_rows(name, pattern):
    pattern = re.compile(pattern)
    with gzip.open(work / f"jawiki-latest-{name}.sql.gz", "rt", encoding="utf-8", errors="replace") as file:
        for line in file:
            if line.startswith(("INSERT INTO", "(")):
                yield from pattern.findall(line)


def wikipedia_titles():
    unescape = lambda s: re.sub(r"\\(.)", r"\1", s).replace("_", " ")
    text = r"'((?:[^'\\]|\\.)*)'"
    target_ids = {unescape(t): i for i, t in sql_rows("linktarget", rf"\((\d+),14,{text}\)")}
    pages, category_names = {}, {}
    for page, namespace, title in sql_rows("page", rf"\((\d+),(\d+),{text},"):
        if namespace == "0":
            pages[page] = unescape(title)
        elif namespace == "14":
            category_names[page] = unescape(title)
    names = {i: t for t, i in target_ids.items()}
    subcategories, members = collections.defaultdict(list), collections.defaultdict(list)
    link = rf"\((\d+),{text},'[^']*',{text},'(page|subcat|file)',\d+,(\d+)\)"
    for page, _, _, kind, target in sql_rows("categorylinks", link):
        if kind == "subcat" and page in category_names:
            subcategories[names.get(target)].append(category_names[page])
        elif kind == "page" and page in pages:
            members[names.get(target)].append(pages[page])
    missing = [c for c in CATEGORIES if c not in members and c not in subcategories]
    print("ないカテゴリ:", missing)
    proper = {t for name, titles in members.items() if name and PROPER_CATEGORY.search(name) for t in titles}
    seen, front, found = set(CATEGORIES), dict(CATEGORIES), {}
    while front:
        following = {}
        for category, depth in front.items():
            for title in members[category]:
                if title not in proper:
                    found.setdefault(title, category)
            for child in subcategories[category] if depth else []:
                if child not in seen and not SKIPPED_CATEGORY.search(child):
                    seen.add(child)
                    following[child] = depth - 1
        print("カテゴリ", len(front), "記事", len(found))
        front = following
    (work / "wikipedia-titles.json").write_text(json.dumps(found, ensure_ascii=False, indent=0))
    return {re.sub(r" \(.*\)$", "", title) for title in found}


def wikipedia_terms():
    titles = wikipedia_titles()
    with bz2.open(work / "mozcdic-ut-jawiki.txt.bz2", "rt", encoding="utf-8") as file:
        for line in file:
            reading, _, _, _, word = line.rstrip("\n").split("\t")
            if word in titles:
                yield reading, word


def skk_words():
    words, is_plain = collections.defaultdict(set), False
    for line in open(work / "SKK-JISYO.L", encoding="euc_jp", errors="replace"):
        if line.startswith(";; okuri-nasi"):
            is_plain = True
        elif is_plain and not line.startswith(";") and " /" in line:
            key, body = line.rstrip("\n").split(" ", 1)
            words[key] |= {field.split(";")[0] for field in body.strip("/").split("/")}
    return words


def mozc_words():
    costs = collections.defaultdict(dict)
    for path in sorted((work / "mozc/src/data/dictionary_oss").glob("dictionary0*.txt")):
        for line in open(path, encoding="utf-8"):
            reading, _, _, cost, word = line.rstrip("\n").split("\t")[:5]
            costs[reading][word] = min(int(cost), costs[reading].get(word, 99999))
    return costs


def usually_katakana(mozc):
    """漢字を使う書き方よりカタカナがはっきり使われやすい読み。"""
    for reading, costs in mozc.items():
        cost = costs.get(katakana(reading), 99999)
        others = [c for word, c in costs.items() if KANJI.search(word)]
        if KANA.fullmatch(reading) and cost <= 8000 and cost + 500 <= min(others, default=99999):
            yield reading


def is_term(reading, word):
    return bool(
        KANA.fullmatch(reading) and 2 <= len(word) <= 20
        and re.fullmatch(r"[一-龥々ぁ-ゖァ-ヶー・A-Za-z0-9α-ωΑ-Ω\-]+", word)
        and re.search(r"[一-龥々ァ-ヶ]", word)
    )


def main():
    terms = collections.defaultdict(list)
    counts = collections.Counter()
    for source, items in [("JMdict", jmdict_terms()), ("Wikipedia", wikipedia_terms())]:
        for reading, word in items:
            if is_term(reading, word) and word not in terms[reading]:
                terms[reading].append(word)
                counts[source] += 1
    print("集めた用語", dict(counts))

    mozc = mozc_words()
    known = skk_words()
    # 読みをそのままカタカナにした語は、カタカナで書くのが普通の読みの印になる。
    usual = set(usually_katakana(mozc))
    lines = []
    for reading in terms.keys() | usual:
        words = terms.get(reading, [])
        added = [w for w in words if w not in known.get(reading, ()) and w != katakana(reading)]
        # 「ー」を含む読みは、ほかの語がなければ印がなくてもカタカナとわかる。
        if reading in usual and ("ー" not in reading or added or reading in known):
            added.insert(0, katakana(reading))
        if added:
            lines.append(f"n{reading} /{'/'.join(added)}/\n".encode())
    output = b"!skkish-dictionary-1\n" + b"".join(sorted(lines))
    (repo / "Keyboard/terms.compiled").write_bytes(output)
    print("SKK用の見出し", len(lines), len(output), "バイト")

    # 元からある語の順位を変えないよう、同じ読みの語より出にくくする。
    lines = []
    for reading, words in sorted(terms.items()):
        existing = mozc.get(reading, {})
        floor = max([7000] + [cost + 1000 for cost in existing.values()])
        for index, word in enumerate(w for w in words if w not in existing):
            # 短い読みはほかの語の一部と紛れやすい。
            cost = max(floor, 9000 - 250 * min(len(reading), 8)) + 300 * index
            lines.append(f"{reading}\t1851\t1851\t{min(cost, 12000)}\t{word}\n")
    (repo / "Mozc/terms.txt").write_text("".join(lines), encoding="utf-8")
    print("Mozc用の語", len(lines))


main()
