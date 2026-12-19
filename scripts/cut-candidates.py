#!/usr/bin/env python3
"""切る場所の候補を出し、つなぎ目の試聴と、切った後の音声を書き出す。

  cut-candidates.py <音声> <scribe.json> <出力フォルダ> [--manual cuts.json] [--keep 3] [--cut 12,15] [--wav]

- 既定で切るのは手動の候補だけ。長い間は一覧に出すだけで、--cut で選んだ番号だけ切る
  （#22 の公開版と照合したところ、人が切ったのは中断と考え込みの4か所だけだったため）
- 長い間: 単語の時刻で --gap 秒以上あいた所のうち、実際に静かな部分だけを --leave 秒まで詰める
  （笑い声や物音が入っている部分は残す）
- 手動の候補: 文字起こしを読んで見つけた中断など。cuts.json は
  [{"start": 秒, "end": 秒, "note": "理由"}]。前後の静かな所で切るよう、両端を少しだけ動かす
- 元の音声は変更しない。必要なのは ffmpeg と Python だけ
"""
import argparse, array, json, math, os, subprocess, sys

R = 16000
STEP = 320  # 20ms

def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("audio"); ap.add_argument("scribe"); ap.add_argument("out")
    ap.add_argument("--manual"); ap.add_argument("--keep", default="", help="切らずに残す候補の番号（カンマ区切り）")
    ap.add_argument("--cut", default="", help="切る「間」の番号（カンマ区切り）")
    ap.add_argument("--gap", type=float, default=3.0)
    ap.add_argument("--leave", type=float, default=1.0, help="詰めた後に残す間（秒）")
    ap.add_argument("--noise", type=float, default=-45.0, help="これより小さければ静かとみなす（dB）")
    ap.add_argument("--wav", action="store_true", help="切った後の音声を、編集用の WAV（32bit float）でも書き出す")
    a = ap.parse_args()
    os.makedirs(a.out, exist_ok=True)

    pcm = array.array("h", subprocess.run(
        ["ffmpeg", "-v", "error", "-i", a.audio, "-ac", "1", "-ar", str(R), "-f", "s16le", "-"],
        check=True, stdout=subprocess.PIPE).stdout)
    total = len(pcm) / R

    def db(i):
        x = pcm[i * STEP:(i + 1) * STEP]
        return 20 * math.log10(max(1.0, math.sqrt(sum(v * v for v in x) / max(1, len(x)))) / 32768)

    def quiet_runs(s, e):
        runs, b = [], None
        lo, hi = int(s * R / STEP), min(int(e * R / STEP), len(pcm) // STEP)
        for i in range(lo, hi + 1):
            q = i < hi and db(i) < a.noise
            if q and b is None: b = i
            if not q and b is not None:
                runs.append((b * STEP / R, i * STEP / R)); b = None
        return runs

    words = [w for w in json.load(open(a.scribe, encoding="utf-8"))["words"] if w["type"] == "word"]

    cuts = []
    for m in (json.load(open(a.manual, encoding="utf-8")) if a.manual else []):
        s, e = m["start"], m["end"]
        # 両端を、近くの静かな所の真ん中へ寄せる。無ければ知らせる
        def snap(t):
            r = [x for x in quiet_runs(max(0, t - .7), min(total, t + .7)) if x[1] - x[0] >= .1]
            if not r: print(f"注意: {clock(t)} の近くに静かな所が無い", file=sys.stderr); return t
            b, c = min(r, key=lambda x: max(x[0] - t, t - x[1], 0))
            return min(max(t, b + .05), c - .05)
        cuts.append({"kind": "中断", "note": m["note"], "parts": [(snap(s), snap(e))]})
    manual = [c["parts"][0] for c in cuts]

    for p, q in zip(words, words[1:]):
        if q["start"] - p["end"] < a.gap: continue
        if any(s < q["start"] and p["end"] < e for s, e in manual): continue
        # 単語の時刻は少しずれるので、前後 0.5 秒ひろげて静かな部分を探す
        parts = [(s + a.leave / 2, e - a.leave / 2)
                 for s, e in quiet_runs(p["end"] - .5, q["start"] + .5) if e - s >= a.leave + .5]
        if parts: cuts.append({"kind": "間", "note": "", "parts": parts})

    cuts.sort(key=lambda c: c["parts"][0][0])
    keep, pick = ({int(x) for x in v.split(",") if x.strip()} for v in (a.keep, a.cut))
    def text(s, e): return "".join(w["text"] for w in words if s <= w["start"] < e)
    for n, c in enumerate(cuts, 1):
        c["no"], c["cut"] = n, n not in keep and (c["kind"] != "間" or n in pick)
        c["sec"] = sum(e - s for s, e in c["parts"])
        c["before"] = text(c["parts"][0][0] - 6, c["parts"][0][0])[-24:]
        c["after"] = text(c["parts"][-1][1] - .3, c["parts"][-1][1] + 6)[:24]

    use = sorted(x for c in cuts if c["cut"] for x in c["parts"])
    saved = sum(e - s for s, e in use)
    with open(f"{a.out}/candidates.md", "w", encoding="utf-8") as f:
        f.write(f"# 切る候補 {len(cuts)}か所（切るのは{sum(c['cut'] for c in cuts)}か所・計{saved:.0f}秒）\n\n"
                f"全体 {clock(total)} → {clock(total - saved)}\n\n| 番号 | 時刻 | 切る長さ | 種類 | 前後の言葉 |\n|---|---|---|---|---|\n")
        for c in cuts:
            f.write(f"| {c['no']}{'' if c['cut'] else '（残す）'} | {clock(c['parts'][0][0])} | {c['sec']:.1f}秒 | "
                    f"{c['kind']}{'：' + c['note'] if c['note'] else ''} | …{c['before']} ✂ {c['after']}… |\n")
    json.dump(cuts, open(f"{a.out}/cuts.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)

    # 残す区間
    keeps, t = [], 0.0
    for s, e in use:
        if s > t: keeps.append((t, s))
        t = max(t, e)
    keeps.append((t, total))
    render(a.audio, keeps, f"{a.out}/edited.mp3")
    if a.wav: render(a.audio, keeps, f"{a.out}/edited.wav")

    # 試聴: つなぎ目の前後4秒ずつ。候補どうしは1.2秒あけ、頭に短い音を入れる
    seq = []
    for c in cuts:
        if not c["cut"]: continue
        s, e = c["parts"][0][0], c["parts"][-1][1]
        seq.append("beep")
        for b, d in keeps:
            b, d = max(b, s - 4), min(d, e + 4)
            if d - b > .02: seq.append((b, d))
    if seq: render(a.audio, seq, f"{a.out}/joins.mp3")
    print(open(f"{a.out}/candidates.md", encoding="utf-8").read())

def clock(t): return f"{int(t // 3600)}:{int(t % 3600 // 60):02d}:{t % 60:04.1f}"

def render(audio, seq, out):
    """区間をつないで書き出す。プチッと鳴らないよう、両端を 10ms だけなめらかにする"""
    fmt = "aresample=44100,aformat=sample_fmts=fltp:channel_layouts=stereo"
    n = sum(x != "beep" for x in seq)
    g = [f"[0:a]{fmt},asplit={n}" + "".join(f"[i{k}]" for k in range(n))]
    k = 0
    for j, x in enumerate(seq):
        if x == "beep":
            g.append(f"sine=f=880:d=0.15:r=44100,volume=0.4,adelay=800:all=1,apad=pad_dur=0.25,{fmt}[o{j}]")
        else:
            s, e = x
            g.append(f"[i{k}]atrim={s:.4f}:{e:.4f},asetpts=PTS-STARTPTS,afade=t=in:d=0.01,"
                     f"afade=t=out:st={max(0, e - s - .01):.4f}:d=0.01[o{j}]"); k += 1
    g.append("".join(f"[o{j}]" for j in range(len(seq))) + f"concat=n={len(seq)}:v=0:a=1,asetpts=N/SR/TB[out]")
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-i", audio, "-filter_complex", ";".join(g),
                    "-map", "[out]", *(["-c:a", "pcm_f32le"] if out.endswith(".wav") else ["-b:a", "128k"]), out], check=True)

main()
