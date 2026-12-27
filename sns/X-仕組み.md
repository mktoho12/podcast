# X の仕組み（アカウント・Bot・鍵・費用）

## アカウント
- **@sharehouseradio**（表示名：シェアハウス管理人の正しいラジオ）。2026-12-23 作成。番組用の Gmail で登録（アドレスはここに書かない）
- プロフィール文：
  > 新宿でエンジニア向けシェアハウスを営む管理人・ときさばさんに、いろんなものの「正しいあり方」を聞くポッドキャスト。聞き手はえむけー。日曜20時、だいたい隔週で更新。いろんな意味でつっこみ待ち。感想は #正しいラジオ で🎧
  - 「日曜20時更新」だけだと毎週更新に見える、というえむけー さんの指摘で「だいたい隔週」を入れた
- ウェブサイト欄：Spotify の番組ページ https://open.spotify.com/show/3Qh0RcmFTJ19zCfLIjixzv
- ヘッダー画像：[x-header.png](x-header.png)（案A を採用。右端が切れないよう左寄せにした版）
- 固定のポスト：#23 の告知を固定するよう提案済み（したかは未確認）

## 投稿の流れ（Bot）
1. AI（Claude Code、または Discord の Bot）が投稿案を作り、`podcast-discord-bot x-draft '本文'` で Discord の #sns運用 に出す（2026-12-24 に専用チャンネルを作成。出し先は固定）
2. 案には投稿予定日時が付く。運営（えむけー さん・ときさば さん）が **2人とも ✅ を付けると、Bot が日時を返信し、その時刻に X に投稿**する。投稿したら X のリンクを #sns運用 に報告する
   - 時刻は、案を出してから24時間以上先で、ほかの投稿と2日あく夜8時。日時の指定もできる（`--at`）
   - 時刻までに ✅ が2人そろわなければ投稿せず、次の枠へ延ばして案の日時を書き換える
3. やめるときは **✅ を外すか、❌ を付ける**（両方あるときは ❌ を優先）
4. 文面を直したいときは、止めてから出し直す

画像付きの案は `podcast-discord-bot x-draft --image 画像.png '本文'`。許可を待たずすぐ出すときは `x-post --image 画像.png '本文'`（`--yes` で公開）。どちらも画像は Discord の Bot の AI からは付けられない

### 文面も自動で考える（2026-12-24 に作り、同じ日に停止）
- **停止中**。AI の文章だと伝わってしまうため（[方針と仮説.md](方針と仮説.md)）。止めたのは `podcast-x-compose.timer`
- 毎週月・木の 12:00 に、AI が文字起こしから題材を選んで1本考え、#sns運用 に予告する。投稿待ちの案があれば何もしない
- **毎回、理念・聞き書き・この `sns/` フォルダの全ファイル・X の数字を読み直す**。方針を変えたいときは [方針と仮説.md](方針と仮説.md) か [書き方.md](書き方.md) を直すか、Discord で Bot に話して聞き書きに残す
- 予告には「🎯 狙い」と、元にした発言の回と時刻が付く
- 編集で切った発言は使わない。公開版と長さが合わない回（#06・#12・#14）は対象外。新しい回は、文字起こしを `transcripts/` に置くと対象になる

コードと案の記録は非公開リポジトリ `~/work/ai/podcast-discord-bot`（`src/x.rs`、`src/serve.rs`、`agent/state/x-drafts.json`）。

## 鍵（中身はどこにも書かない）
- 認証は **OAuth 2.0**（2026-12-01 以降に作った X のアプリは OAuth 1.0a が使えない）
- 権限：`tweet.read`・`users.read`（必須）、`tweet.write`、`media`（画像。2026-12-25 に追加）、`offline.access`（Refresh Token）。DM の権限は外した
- **開発者ページの Generate では `media` を選べない**。鍵を取り直すときは、Mac から `podcast-discord-bot/deploy/x-auth.py` を動かし、ブラウザで許可する（やり方はファイルの冒頭。家の外からは Tailscale のアドレスを使う）
- Client ID・Client Secret・最初の Refresh Token は `podcast-discord-bot/.env`（chmod 600）
- 使うたびに変わる最新のトークンは `~/.config/podcast-discord-bot/x-token.json`（600。Discord の AI からは読めない場所）
- Access Token は2時間、Refresh Token は6か月で切れる。切れないよう **毎週月曜 05:00 に `podcast-x-keepalive.timer` が更新**する
- つながるかの確認：`podcast-discord-bot x-me` → `sharehouseradio` と出れば OK

## 数字の記録（2026-12-24 に作成）
- Bot が毎日 08:50 に、過去30日の投稿の表示回数・プロフィールを見た数・リンクを押した数などを記録する
- 後ろの2つは **投稿から30日で X から取れなくなる**（[公式](https://docs.x.com/x-api/fundamentals/metrics)）ので、毎日残す
- 毎週水曜 09:00 に #運営 へまとめを出す（初回は 2026-12-30）
- 記録は `podcast-discord-bot/agent/state/x-metrics.jsonl`

## 費用（使った分だけ。開発者ページの Billing → Credits で前払い）
- 投稿は第三者の解説記事の数字（公式で要確認）：文章だけ 約$0.015、URL 付き 約$0.20
- 読み取りは[公式の料金ページ](https://docs.x.com/x-api/getting-started/pricing)で確認（2026-12-24）：1件 $0.005、自分の投稿を自分のアプリで読むと $0.001
- 週に数件なら月数百円。えむけー さんの了承済み（月数百円まで）
