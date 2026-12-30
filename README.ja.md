<div align="center">

<img src="assets/icon.png" width="128" alt="PokeTokenBarV2 アイコン">

# PokeTokenBarV2

**あなたのAIコーディングトークンを、ポケモンに — メニューバーで。**

[![macOS](https://img.shields.io/badge/macOS-14%2B-0969da)](https://www.apple.com/macos/)
[![Swift](https://img.shields.io/badge/Swift-6-f05138)](https://swift.org)
[![License](https://img.shields.io/badge/license-MIT-3fb950)](LICENSE)



[English](README.md) · [한국어](README.ko.md) · **日本語**

</div>

> **PokeTokenBarV2 は chattymin の [PokeTokenBar](https://github.com/chattymin/PokeTokenBar) をもとにした非公式フォークです。** 原作者が配布・サポートしているアプリではありません。
>
> **原作との違い:** 卒業する相棒1匹の代わりに手持ち6匹とボックス、#1025までの全国図鑑、進化アイテム・隠し条件・メガシンカ・キョダイマックス・リージョンフォーム、近くの Mac との交換。ふしぎなアメ・ミント・タマゴの等級・アップデート確認はありません。
>
> **ビルドとインストール**（リリースのダウンロードと Homebrew はありません）: `./scripts/build-app.sh` が `/Applications/PokeTokenBarV2.app` をインストールします。原作アプリと同時に起動できます。初回起動時に原作のセーブと設定をコピーし、元のデータは変更しません。
>
> 以下の手持ちと進化の画像は V2 の画面です。ほかのスクリーンショットとアニメーションの多くは原作アプリで作られたものです。

PokeTokenBarV2 は、すでに使っている AI コーディングトークン（Claude Code・Codex・Gemini CLI・Antigravity・OpenCode・Hermes Agent・Cursor・Grok CLI・Copilot CLI・Kiro CLI・Pi Agent・omp・omo・Aside・Kimi Code・Devin CLI）を、macOS メニューバーの **ポケモンの手持ち** に変えます。トークンを使うとタマゴが孵化し、実際の進化ラインに沿って進化し、図鑑が埋まっていきます。その下には正確な使用量トラッカーがあります。今日の使用量・コスト、公式の5時間／週間上限をローカルログから直接読み取ります。

> トークン使用量はローカルの Claude Code・Codex・Gemini CLI・Antigravity・OpenCode・Hermes Agent・Cursor・Grok CLI・Copilot CLI・Kiro CLI・Pi Agent・omp・omo・Aside・Kimi Code・Devin CLI データから直接読み取ります（`totalTokens` = input + output + cache、ローカル日付）— 外部 CLI 不要。非公式・非商用のポケモンファンプロジェクトです — [ライセンス & 免責](#ライセンス--免責) を参照。

## なぜ

- **開くのが楽しい使用量トラッカー。** 使用量がポケモンを育てます — 孵化し、進化して図鑑を埋めます。色違い1匹が、また開く理由になります。
- 今日のトークン使用量とコストを一目で — ダッシュボードもブラウザタブも不要。
- 公式上限とリセットのカウントダウンを確認。OpenCode Go の利用枠と Grok CLI のサブスクリプションクレジットに対応し、対応する5時間ウィンドウには burn-rate 予測も表示します。

<div align="center">
<img src="assets/screenshot-home.png" width="420" alt="ポップオーバー ホーム — パートナー、今日のトークン、日別グラフ">
</div>

## しくみ

1. 🥚 **いつも通りコーディング。** コーディングツールで使うトークンがタマゴを温め、代表ポケモンを育てます。ほかに何も動かす必要はありません。
2. 🐣 **孵化。** [PokéAPI](https://pokeapi.co/) の実際の進化系統を持つポケモンが生まれます。それぞれにせいかくがあり、まれに **✨ 色違い** が生まれます。
3. ⚡ **進化。** レベルが上がると進化ツリーに沿って育ちます。進化アイテム、隠し条件、交換が必要な種もいます。
4. 👥 **ずっと一緒。** 手持ちに6匹、残りは30匹入るボックス（最大10個）に入り、出会った種は **図鑑** に記録されます。
5. 🛒 **ショップ。** 使ったトークンが通貨です。[ショップの価格](#ショップの価格)をご覧ください。

## ショップの価格

| 商品 | 使ったトークン |
| --- | --- |
| タマゴ | 5億 |
| 進化アイテム | 5億 |
| 追加ボックス（30匹） | 10億 |
| メガストーン | 12.5億 |
| ダイスープ | 12.5億 |
| がくしゅうそうち | 15億 |
| ひかるおまもり | 50億 |

## ツアー

<table>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-v2-party-ja.png" width="300" alt="代表ポケモンと手持ち5匹が並ぶホーム画面"><br><small>サンプルのポケモンで V2 の画面をローカル描画した画像です。</small></td>
<td width="55%" valign="middle">
<h3>6匹の手持ち</h3>
代表ポケモンが手持ちの先頭に立ち、メニューバーに表示されます。がくしゅうそうちを使うと、ほかの手持ちのポケモンが経験値を半分受け取ります。残りのポケモンはボックスで過ごし、育てないポケモンは逃がせます。
</td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-v2-evolution-ja.png" width="300" alt="イワンコ、ダクマ、ナミイルカの進化条件"><br><small>サンプルのポケモンで V2 の画面をローカル描画した画像です。</small></td>
<td width="55%" valign="middle">
<h3>進化の条件</h3>
ポケモンごとに進化に必要な条件を表示します。イワンコは昼、夕方、夜で姿の違うルガルガンに進化します。ダクマは2つのかけじくのどちらかを使います。手持ちの顔ぶれや代表として過ごした時間などの隠し条件は、進化後の種が図鑑に登録されるまでヒントだけが表示されます。
</td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/floating-pet.gif" width="340" alt="デスクトップのフローティングペット — ホバー表示と右クリックメニュー"></td>
<td width="55%" valign="middle">
<h3>🐾 デスクトップに置く</h3>
パートナーをメニューバーからデスクトップへ、48〜384px の好きなサイズで。ホバーで今日の使用量、右クリックでメニュー、ドラッグで移動できます。タマゴをクリックするとお祈りし、孵化したポケモンならポップオーバーを開きます。<b>右クリック → 開く</b>ならいつでも開けます。上限アラートは吹き出しでも表示されます。
</td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-pet-interactions-ja.png" width="300" alt="お祈り・なでる動作・エージェントの入力待ちを個別に描画したペットサンプル"><br><small>実際の UI コンポーネント · サンプル状態</small></td>
<td width="55%" valign="middle">
<h3>小さな反応を楽しむパートナー</h3>
フローティングペットの上でポインタを動かしてなでたり、タマゴをクリックしてお祈りしたりできます。小さな反応、ときどき現れるイベントの吹き出しも。これらは演出で、お祈りによって孵化確率や成長報酬は変わりません。30回のお祈りごとに一言とともに使用量を更新することがあります。エージェントの作業・入力待ち・完了への反応は<a href="#エージェントの動き">手動設定</a>で使えます。
</td>
</tr>
<tr>
<td width="55%" valign="middle">
<h3>メニューバーの相棒</h3>
代表ポケモンのスプライト（アニメーションがあれば動きます）が今日のトークン合計（compact、例：<code>200.7M</code>）の隣に住んでいます。今日のコスト（<code>$</code>）や公式上限 <code>%</code> を追加しても、すべてオフにしてキャラクターだけにしても。
<b>設定 → メニューバーに表示 → ポケモンの成長率</b>をオンにすると、タマゴの孵化、または次の進化までの進捗が表示されます。
</td>
<td width="45%" align="center"><img src="assets/menubar.gif" width="240" alt="メニューバー"><br><img src="assets/screenshot-menu-growth-ja.png" width="240" alt="ポケモンの成長率を表示するメニューバー"></td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/shiny-banner.gif" width="340" alt="通常 vs 色違い"></td>
<td width="55%" valign="middle">
<h3>✨ ごくまれな偶然、色違い</h3>
色違いはメニューバー・ホームカード・図鑑で専用カラーになり、進化しても維持されます。図鑑のマスでも所持している色違いの色と ✨ を表示し、詳細で所持している通常・色違いの姿を切り替えられます。アンノーンのマスは A のままで、文字と色は詳細で選びます。専用通知で孵化の瞬間をお知らせします。
</td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-pokemon-forms-ja.png" width="300" alt="ロトムのフォルム選択とフォルムごとの個体"><br><small>サンプルのポケモンで実際の UI をローカル描画した画像です。</small></td>
<td width="55%" valign="middle">
<h3>同じ種の別の姿も集める</h3>
ロトムの家電、シェイミのランドフォルムとスカイフォルム、シキジカの季節、アンノーンの文字などのフォルムと、アローラ、ガラル、ヒスイ、パルデアのリージョンフォームを集められます。リージョンフォームがある系統は、孵化のとき20%の確率でリージョンフォームになります。進化形だけにある場合は、進化したあとに姿が現れます。ルガルガン、ノココッチ、ウーラオス、イダイトウの姿は進化するときに決まります。図鑑で収集数とフォルムごとの個体を確認し、手持ちの個体を代表にすると、その姿がメニューバーとデスクトップに表示されます。姿は保存とエクスポートでも維持されます。リージョンフォーム以外のフォルムのタイプ・能力値・特性はデフォルトの姿のデータを表示します。
</td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-provider-settings-ja.png" width="300" alt="ツールごとの記録をオン・オフにする設定画面"></td>
<td width="55%" valign="middle">
<h3>設定はお好みで</h3>
<b>設定 → 集計するプロバイダー</b>で記録するツールを選択。オフにすると、そのプロバイダーの読み取りを停止し、タブ・合計・ポケモンの成長・公式上限の取得から除外します。メニューバー表示項目、更新間隔（1–15分／手動）、ログイン時起動、使用量とパートナーの通知も設定できます。<b>韓国語／英語／日本語／スペイン語／フランス語／ポルトガル語／ドイツ語／ロシア語</b>の UI に対応し、ポケモンの名前・情報に翻訳がなければ英語を使います。
</td>
</tr>
<tr>
<td width="55%" valign="middle">
<h3>📊 公式の上限、Antigravity にも</h3>
Antigravity 2.0 と IDE が推定値ではなく実際のクォータを返します。Gemini モデル群と Claude &amp; GPT モデル群がそれぞれ <b>5時間</b>・<b>週間</b> のバケットとリセットのカウントダウンを持ち、Claude Code・Codex と並んで表示されます。バックグラウンドではトークンファイルを読み、OAuth 資格情報を自動更新できます。手動更新では Keychain にアクセスする場合があります。
</td>
<td width="45%" align="center"><img src="assets/screenshot-antigravity-limits-ja.png" width="300" alt="Antigravity の公式上限 — モデル群ごとの5時間・週間バケット"></td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-scan-folders-ja.png" width="300" alt="設定 → 詳細の追加スキャンフォルダ"></td>
<td width="55%" valign="middle">
<h3>📁 ログが既定の場所にないときは指定できます</h3>
ツールがセッションを既定のパスの外に置く場合は <b>設定 → 詳細</b> で独自のルートを追加してください — カンマ・改行区切り、<code>*</code> ワイルドカード、いま何個のフォルダが一致しているかをその場で表示します。プロバイダーごとにリストが分かれているので、あるツールのフォルダが別のツールのパーサーに渡ることはなく、追加したパスは既定のパスを置き換えるのではなく加算されます。
</td>
</tr>
<tr>
<td width="55%" valign="middle">
<h3>🔑 Keychain なしで公式上限</h3>
キャッシュされた上限トークンが切れると、公式の Claude 上限は更新を押すまで止まり、その更新が Keychain のパスワードプロンプトを出すことがありました。代わりに <b>設定 → 詳細</b> に <b>claude.ai セッションキー</b> を貼り付けてください — 上限を claude.ai から直接読むので Keychain には一切触れず、自動ポーリングが最新に保ち、保存した瞬間にキーを検証します。
</td>
<td width="45%" align="center"><img src="assets/screenshot-session-key-ja.png" width="300" alt="設定 → 詳細の claude.ai セッションキー"></td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-model-breakdown-ja.png" width="300" alt="Pi のモデル別トークン内訳"></td>
<td width="55%" valign="middle">
<h3>🧮 一つのセッションログに複数のモデル</h3>
Pi は複数のモデルを一つのセッションログに流すことがあります。使用量は一律の「pi」ではなく<b>実際のモデル id</b> に帰属するようになり、一日に複数のモデルを使った場合はポップオーバーが本日のトークンをモデルごとに大きい順で表示します。
</td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-pokemon-profile-ja.png" width="300" alt="一匹ごとに固有のプロフィール"></td>
<td width="55%" valign="middle">
<h3>一匹ごとに固有のプロフィール</h3>
<b>図鑑</b>で種を開くと、個体ごとのレベル・性別・せいかく・とくせい・個体値・計算された能力値を確認できます。種の説明ととくせいは選択言語を優先し、PokéAPIに翻訳がない場合は英語を使用します。
</td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-activity-views-ja.png" width="300" alt="期間を選べる棒グラフと16週間の活動グリッド"></td>
<td width="55%" valign="middle">
<h3>活動を好きな表示で</h3>
棒グラフの見出しから<b>7日・14日・21日・今月</b>を選択。複数のツールを使うとツール別に積み上がり、ホバーで日別合計と内訳を確認できます。<b>グラフをクリック</b>すると<b>16週間の活動グリッド</b>に切り替わり、棒グラフの選択期間とは別の範囲を表示します。静かな日もローカルに保存した履歴とラベル付きの振り返りボタンが残り、2日以上の連続使用は炎のバッジに表示されます。
</td>
</tr>
<tr>
<td width="45%" align="center"><img src="assets/screenshot-quota-alignment-ja.png" width="300" alt="一目でわかる上限"></td>
<td width="55%" valign="middle">
<h3>一目でわかる上限</h3>
リセットのカウントダウンに実際の時刻を添え、すべての上限行の色付きパーセントを右端に揃えます。設定で使用量・残量を選ぶと、数値とグラフの両方が同じ基準に切り替わります。
</td>
</tr>
</table>

## そのほかにも

- **持ち物** — ポケモンを選んでバッグのボタンを押すと、道具を持たせられます。すでに道具を持っているポケモンは、道具アイコンをクリックして替えたり、返してもらったりできます。1匹が持てる道具は1つです。
- **メガシンカ** — メガストーンを持ったポケモンは、無料で何度でもメガシンカし、元の姿に戻せます。レックウザにメガストーンは必要ありません。
- **キョダイマックス** — キョダイマックスできる種（リージョンフォームは除く）にダイスープを一度食べさせると、キョダイマックスの姿を無料で切り替えられます。
- **交換** — V2 を起動している近くの Mac と、ボックスのポケモンかタマゴを1つずつ交換します。両方が確認すると成立します。交換で進化するポケモンは条件が合えば受け取ったときに進化し、ポケモンごとにおやが記録されます。
- **ポケルス** — トークンを使った日に代表ポケモンが感染することがあり、手持ちの隣のポケモンにうつることもあります。感染したポケモンは1〜4日間、経験値を2倍受け取ります。
- **成長の進捗** — 最終進化形をすでに持っている系統から孵化すると<b>2倍の速さ</b>で育ちます。ホームの孵化・成長バーにポインタを重ねると使用量・目標と進捗率を表示します。
- **メニューバーのショートカット** — 右クリック・Control クリックで今日の概要、更新、図鑑、設定、フローティングペットの表示切替、終了メニューを開きます。
- **低電力モード** — メニューバーのアニメーションはバッテリー優先の品質で継続します。
- **再接続時の更新** — ネットワークが復帰すると使用量と上限を更新します。
- **アニメーション品質** — メニューバーのスプライトとフローティングペットの滑らかさを選べます（バッテリー優先／標準／滑らか）。常に表示される2つの表面が同じ設定を共有します。既定の「バッテリー優先」はこの設定が入る前と同じフレームレートで、「標準」「滑らか」はバッテリーを多く使います（実測アイドル CPU 約1.8%／約5.1%）。
- **サービス別タブ** — Claude Code・Codex・Gemini CLI・Antigravity・OpenCode・Hermes Agent・Cursor・Grok CLI・Copilot CLI・Kiro CLI・Pi Agent・omp・omo・Aside・Kimi Code・Devin CLI のうち2つ以上が検出されると、小さなタブでサービス別の詳細を切替（今日の合計は合算のまま）。
- **公式の上限** — Claude・Codex・Antigravity の上限とリセットのカウントダウン、OpenCode Go の5時間・週間・月間利用枠、Grok CLI の週間サブスクリプションクレジットを表示します。利用可能な上限は各ツールのログイン・契約により異なります。
- **連続使用日数** — 2日以上続けて使うと、振り返りボタンの横に炎と日数が表示されます。今日の最初の使用で記録を延ばすまでは灰色です。
- **スプライトの復旧** — アニメーションのダウンロードが失敗すると、代替画像を表示したまま自動で再試行します。
- **追加スキャンフォルダ** — 既定のパスの外にあるログのために、プロバイダーごとにスキャンルートを追加（設定 → 詳細）。
- **複数の Claude アカウント** — 設定フォルダ（`CLAUDE_CONFIG_DIR`）ごとにログインした Claude Code アカウントには公式上限の下にそれぞれのタブが付き、ゲージ・通知・今日/今月のトークンを個別に表示します。`~/.claude-*` フォルダとエクスポートされた `CLAUDE_CONFIG_DIR` は自動で見つけ、それ以外の場所は設定 → 詳細で追加します。メニューバーの上限 %・コンパニオンの様子・予測は最後に使ったアカウントに従います（設定 → 一般 → 追跡する Claude アカウント）。アカウントごとに claude.ai セッションキーを設定でき（設定 → 詳細）、Keychain なしでもそのアカウントの上限が更新され続けます。
- **消費予測** — 現在の5時間ウィンドウが100%に達する時刻を予測。
- **使用量のふりかえり** — 週・月・年ごとの図鑑風まとめ（合計・ゲージ・前の期間との比較・最高の日・最長連続）。ゲージにポインタを重ねると日付と省略しないトークン数を表示し、今週／今月／今年ボタンで現在の期間に戻れます。記録は今年と昨年分をローカルに保存します。

- **ローカルセーブのバックアップ** — 自動スナップショットと破損時の復旧に対応し、設定から以前の保存状態を復元できます。バックアップ履歴は折りたたんだ状態で開き、展開して確認できます。**スナップショットを作成**は一覧の外からすぐに使えます。
- **ポケモンのフォルム** — 別のフォルムとリージョンフォームを集め、フォルムごとの個体を確認できます。姿は進化・保存・エクスポートでも維持され、以前のアンノーンの文字データも読み込めます。[フォルム一覧](docs/reference/pokemon-forms.md)をご覧ください。
- **上限の使用ペース** — ゲージの経過時間マーカーと6段階の色で使用ペースを確認できます。メニューバーの上限割合にも同じ色を使用します。

<img src="assets/screenshot-usage-recap-ja.png" width="360" alt="選択した期間の使用量の振り返り">

<small>上のホーム・設定・フォルム・活動・ペット操作・振り返り画像は、サンプルデータで実際の UI をローカル描画したものです。ペットのボードは、個別に描画した実際の UI コンポーネントを組み合わせています。 GIF は説明用デモで、以前の配置を示す場合があります。</small>

## エージェントの動き

フローティングペットが AI コーディングエージェントの状態に合わせて動きます。作業中は弾み、入力が必要なときは吹き出しで呼び、作業が終わるとマウスカーソルのそばへ駆け寄ります。エージェントは URL で状態を伝えます:

設定は任意で、手動です。PokeTokenBarV2 がエージェントのフックをインストールしたり、エージェントの設定ファイルを編集したりすることはありません。フローティングペットと**エージェントの動きに反応**をオンにして、次のフックを追加してください。

```text
poketokenbarv2://agent?state=<working|waiting|done|idle>[&label=<name>][&message=<text>]
```

- `label` と `message` は任意です。URL エンコードして渡すと、プレーンテキストで表示されます。`label`（最大 24 文字）はエージェントの名前で、複数のエージェントが同時に動いてもそれぞれの状態を別々に持ちます。label がなければ、すべてのイベントを 1 つのエージェントとして扱います。
- `working` は 10 分間新しい通知がなければ通常の状態に戻ります。`done` は約 6 秒表示されたあとペットが元の位置へ戻り、`waiting` はそのエージェントの次のイベントかペットのクリックまで残ります。
- エージェントが複数あるときは質問が優先です。吹き出しには最後に待ち始めたエージェントと、ほかに待っている数が表示され、どれか 1 つでも作業中ならペットは弾み続けます。`done` は数秒間 label を表示したあと、前の吹き出しに戻ります。ペットをクリックするとすべての質問が消え、タマゴの表示中ならお祈りし、孵化したポケモンならポップオーバーを開きます。タマゴの表示中は右クリック → 開くで開けます。label は最大 8 個まで追跡します。
- 上限アラートの吹き出しが優先されます。視差効果を減らす・低電力モードでは動かずに吹き出しだけを表示します。
- フローティングペットがオフのときは何も起きません。反応をオフにするには **設定 → フローティングペット → エージェントの動きに反応**。

**Claude Code** — 次の内容を `~/.claude/poketokenbarv2.sh` に保存します。セッションごとにプロジェクトフォルダ名を label として付けるため、同じフォルダの 2 つのセッションは 1 つの label を共有します。`pgrep` はアプリを終了したあとにフックがアプリを再起動しないようにし、`open -g` はターミナルのフォーカスを奪いません。

```sh
#!/bin/sh
# PokeTokenBar agent hook: sh ~/.claude/poketokenbarv2.sh <working|waiting|done>
# Labels the agent with the project folder name, percent-encoded (perl ships with macOS).
pgrep -xq PokeTokenBarV2 || exit 0
label=$(printf %s "${CLAUDE_PROJECT_DIR##*/}" | perl -pe 's/([^A-Za-z0-9._~-])/sprintf("%%%02X", ord $1)/ge')
open -g "poketokenbarv2://agent?state=$1&label=$label" >/dev/null 2>&1
exit 0
```

次に `~/.claude/settings.json` にフックを追加します。`Notification` の matcher は Claude Code のアイドル通知を除外します。これがないと、ターンが終わるたびに「waiting」の吹き出しが残ります。ターンを中断すると（Esc）`Stop` は発火しないため、10 分のタイムアウトか `idle` を送るまでペットは作業中のままです。

```json
{
  "hooks": {
    "UserPromptSubmit": [{ "hooks": [{ "type": "command", "command": "sh ~/.claude/poketokenbarv2.sh working || true" }] }],
    "PostToolUse": [{ "matcher": "*", "hooks": [{ "type": "command", "command": "sh ~/.claude/poketokenbarv2.sh working || true" }] }],
    "PreToolUse": [{ "matcher": "AskUserQuestion", "hooks": [{ "type": "command", "command": "sh ~/.claude/poketokenbarv2.sh waiting || true" }] }],
    "Notification": [{ "matcher": "permission_prompt|elicitation_dialog", "hooks": [{ "type": "command", "command": "sh ~/.claude/poketokenbarv2.sh waiting || true" }] }],
    "Stop": [{ "hooks": [{ "type": "command", "command": "sh ~/.claude/poketokenbarv2.sh done || true" }] }]
  }
}
```

**ほかのエージェント** — フックやスクリプトから URL を開きます。例: `pgrep -xq PokeTokenBarV2 && open -g 'poketokenbarv2://agent?state=done&label=my-app&message=Build%20passed' >/dev/null 2>&1 || true`

## 対応ツール

| ツール | 集計範囲 | 公式の上限 |
|---|---|---|
| **Claude Code** | 今日 · 5時間ブロック · 週 · 月 | ✅ 5時間／週間 |
| **Codex** | 今日 · 週 · 月 | ✅ 5時間／週間 |
| **Gemini CLI** | 今日 · 週 · 月 | — |
| **Antigravity** | 今日 · 5時間ブロック · 週 · 月 | ✅ 5時間／週間 |
| **OpenCode** | 今日 · 5時間ブロック · 週 · 月 | ✅ 5時間／週間／月間（OpenCode Go） |
| **Hermes Agent** | 今日 · 5時間ブロック · 週 · 月 | — |
| **Cursor** | 今日 · 5時間ブロック · 週 · 月 | — |
| **Grok Build CLI** | 今日 · 5時間ブロック · 週 · 月 | ✅ クレジット上限（週間） |
| **Copilot CLI** | 今日 · 5時間ブロック · 週 · 月 | — |
| **Kiro CLI** | 今日 · 5時間ブロック · 週 · 月 | — (推定値) |
| **Pi Agent** | 今日 · 5時間ブロック · 週 · 月 | — |
| **omp** (oh-my-pi) | 今日 · 5時間ブロック · 週 · 月 | — |
| **omo** (senpi) | 今日 · 5時間ブロック · 週 · 月 | — |
| **Aside** | 今日 · 5時間ブロック · 週 · 月 | — |
| **Kimi Code** | 今日 · 5時間ブロック · 週 · 月 | — |
| **Devin CLI** | 今日 · 5時間ブロック · 週 · 月 | — |

Grok のトークン使用量は Grok Build CLI のローカルセッションログ、週間サブスクリプションクレジットは CLI に保存されたログインから取得します。期限が切れたら Grok CLI を一度起動して更新してください。OpenCode Go の上限には OpenCode が保存した Go API キーを使います。Grok Bot のクラウド使用量と、そのクラウド契約の上限は連携していません。

すべてローカルから読み取り — 外部の使用量CLIは不要。ツールはプロバイダーの実装と登録で追加します（[CONTRIBUTING.ja.md](CONTRIBUTING.ja.md) 参照）。

## インストール

macOS 14 以降と Swift 6 ツールチェーンが必要です。

```sh
git clone https://github.com/bbabi0901/PokeTokenBarV2.git
cd PokeTokenBarV2
./scripts/build-app.sh       # release → PokeTokenBarV2.app → /Applications
```

## データソース

| ソース | 用途 | 備考 |
|---|---|---|
| `~/.claude/projects/**/*.jsonl`、`<設定フォルダ>/projects/**/*.jsonl` | Claude Code daily/blocks/weekly/monthly | 直接読み取り；メッセージ id で重複排除；増分キャッシュ |
| `~/.claude.json`、`~/.claude-*/.claude.json` | Claude アカウント：ログイン中の設定フォルダとアカウント名 | `oauthAccount` ブロックのみ使用；エクスポートされた `CLAUDE_CONFIG_DIR` と設定 → 詳細のフォルダも対象 |
| `~/.claude/history.jsonl`、`<設定フォルダ>/history.jsonl` | アカウントごとの Claude トークン；最後に使ったアカウント | セッション id とプロンプト時刻のみ読み取り、プロンプト本文は読みません；追加された行だけを読み取り |
| `~/.gemini/tmp/**/chats/*.json(l)` | Gemini CLI daily/monthly | セッションレコード（メッセージ別 `tokens`）；週間 = daily 合算 |
| `~/.gemini/antigravity/conversations/*.db`<br>`~/.gemini/antigravity-cli/conversations/*.db`<br>`~/.gemini/antigravity-ide/conversations/*.db` | Antigravity daily/blocks/weekly/monthly | SQLite 読み取り専用；Cascade protobuf blob の呼び出し単位の使用量；Antigravity 2.0/Core, CLI, IDE をサポート；Gemini には合算しない独立プロバイダ；サブスクのためコストは推定しない |
| `~/.codex/sessions/**/*.jsonl` | Codex daily/monthly | `token_count` イベント；週間 = daily 合算 |
| `~/.local/share/opencode/opencode.db` | OpenCode daily/blocks/weekly/monthly | SQLite 読み取り専用；レガシー `storage/message` JSON にも対応 |
| `~/.hermes/state.db` | Hermes Agent daily/blocks/weekly/monthly | SQLite 読み取り専用；セッショントークン合計と保存済みコスト |
| `~/Library/Application Support/Cursor/User/globalStorage/state.vscdb` | Cursor daily/blocks/weekly/monthly | SQLite 読み取り専用のフォールバック（`cursorDiskKV` バブルエントリの `tokenCount`）；サインイン時は `cursor.com` ダッシュボード API が主ソース（プライバシー参照） |
| `cursor.com`（ダッシュボード API） | Cursor daily/blocks/weekly/monthly | 非公式 JSON endpoint（`get-filtered-usage-events`）；セッションは `state.vscdb` の `cursorAuth/accessToken` または `CURSOR_SESSION_TOKEN`；プロバイダー更新のたびに再取得；ネットワーク失敗時はアカウント単位に分離された最大6時間以内のディスクキャッシュで代替；`CURSOR_USAGE_API=0` で無効化 |
| `opencode.ai`（OpenCode Go 使用量 API） | OpenCode Go 公式の5時間／週間／月間の使用率 | opencode.ai コンソールが使う非公式 JSON エンドポイント（`/zen/go/v1/usage`）；`opencode.db` の `credential` テーブルにある OpenCode Go API キー（なければ `auth.json`）を Bearer で使用；Go キーがある場合のみ呼び出し、失敗時は上限のみ非表示 |
| `cli-chat-proxy.grok.com`（Grok 課金 API） | Grok 公式のクレジット上限（現在の期間） | Grok CLI の `/usage` 画面が使う非公式 JSON エンドポイント（`/v1/billing?format=credits`）；`$GROK_HOME/auth.json`（既定 `~/.grok`）のアクセストークンを Bearer で使用；トークンを自分では更新しないため、ログイン期限切れ時は Grok を一度実行するよう案内；失敗時は上限のみ非表示 |
| `api2.cursor.sh`（ダッシュボード上限 API） | Cursor 公式の月間 included usage | Connect RPC `GetCurrentPeriodUsage`；`state.vscdb` または `CURSOR_SESSION_TOKEN` の Bearer JWT；usage events と同じ無効化スイッチ |
| `~/.grok/sessions/**/updates.jsonl` | Grok Build CLI daily/blocks/weekly/monthly | `turn_completed` レコード（ターン単位の `usage`、サーバー報告のコスト）；`$GROK_HOME` を設定していればそのパス；サブエージェントのセッションは親ターンに合算済みのため除外 |
| `~/.copilot/session-store.db` | Copilot CLI daily/blocks/weekly/monthly | SQLite 読み取り専用；`assistant_usage_events` の1行が API 呼び出し1回；`$COPILOT_HOME` を設定していればそのパス；`input_tokens` にキャッシュ分が含まれるため cache read/write を差し引いて集計；premium request 課金のためコストは推定しない |
| `~/Library/Application Support/kiro-cli/data.sqlite3`<br>`~/.kiro/sessions/cli/*.jsonl`<br>`~/.kiro/sessions/<ws>/<session>/messages.jsonl` | Kiro CLI daily/blocks/weekly/monthly | 2.20 以前の SQLite と 2.20+ / `--v3` の JSONL。どちらも実トークン数を記録しないため、input は毎ターン再送される累積会話テキストをバイト÷4 で**推定**。`usage_summary` のクレジットは USD に換算しない。`/clear`・圧縮で消えた SQLite 会話の集計済みトークンはアプリ再起動まで数え続ける。`$KIRO_CLI_HOME` と `$KIRO_HOME` に対応 |
| `~/.pi/agent/sessions/**/*.jsonl` | Pi Agent daily/blocks/weekly/monthly | 全プロジェクトの保存済み usage を直接集計；`$PI_CODING_AGENT_DIR`・`$PI_CODING_AGENT_SESSION_DIR` override 対応；output には reasoning がすでに含まれるため二重計上しない；fork のコピーは entry ID で重複排除；記録されたコストを使用 |
| `~/.omp/agent/sessions/**/*.jsonl` | omp (oh-my-pi) daily/blocks/weekly/monthly | pi 形式セッション JSONL；すべての assistant `usage` イベントを合算（巻き戻した分岐も請求済みトークン）し、サブエージェントのセッションファイルも親に折り込まれないため合算対象；`$OMP_CODING_AGENT_DIR` を尊重；イベントごとの `cost` が記録されていればそのまま信頼；`bridge/` 以下の変換コピーは原本側で集計済みのため除外 |
| `~/.omo/agent/sessions/**/*.jsonl`<br>`~/.senpi/agent/sessions/**/*.jsonl` | omo (senpi) daily/blocks/weekly/monthly | senpi `docs/session-format.md` の pi 形式 JSONL；assistant usage、ネストした `toolResult.usage`、compaction/branch-summary usage を合算；output には reasoning が含まれる；`cacheWrite1h` は cache write に加算；`$OMO_CODING_AGENT_DIR` と `$SENPI_CODING_AGENT_DIR` を尊重；記録された `usage.cost` は価格見積もりでありサブスクリプション請求額ではない |
| `~/.aside/u/*/state.db` | Aside daily/blocks/weekly/monthly | SQLite のターン合計を読み取り専用で集計；削除済みターンはスキャンキャッシュのリセットまで集計を保持；記録されたコストのみ使用 |
| `~/.kimi-code/sessions/**/agents/*/wire.jsonl` | Kimi Code daily/blocks/weekly/monthly | すべての `usage.record`（リクエスト単位、`turn`・`session` スコープ）をメイン・サブエージェントの wire ファイル全体で合算；`$KIMI_CODE_HOME` と Kimi デスクトップのランタイムルートを尊重；`/fork` のコピーはレコード内容で重複除去；Kimi はコストを記録しないためコストは「なし」と表示 |
| `~/.local/share/devin/cli/sessions.db` | Devin CLI daily/blocks/weekly/monthly | SQLite を読み取り専用で参照；`message_nodes` の metrics とセッションのモデルを結合；input とキャッシュの各トークンは別集計；同じセッションの分岐コピーは message ID で重複除去；`$XDG_DATA_HOME` と追加スキャンフォルダに対応；コストは推定しない |
| Keychain（`Claude Code-credentials`、ほかの設定フォルダごとに `Claude Code-credentials-<hash>`）/ `<設定フォルダ>/.credentials.json` → `api.anthropic.com` | アカウントごとの Claude 公式 5h/週間 % | 非公式 endpoint；Keychain は**更新ボタンを押した時のみ**読み取り — 自動更新では読みません |
| `codex app-server` | Codex 公式 5h/週間 % | ローカル子プロセス；アカウント snapshot のみ、モデル turn なし |
| [PokéAPI](https://pokeapi.co/) — `pokeapi.co`, `graphql.pokeapi.co` | ポケモンの種・能力値・特性・進化 | ランタイム取得；ローカルキャッシュ、バンドルしない |
| `raw.githubusercontent.com/PokeAPI/sprites` | ポケモン・アイテムのスプライト | ランタイム取得；Application Support にキャッシュ、バンドルしない |
| `status.claude.com`, `status.openai.com` | プロバイダ障害バナー | statuspage の要約；表示専用 — 設定でオフにできます |

ログが**上記の既定パスの外**にある場合は、**設定 → 詳細 → 追加スキャンフォルダ**にそのフォルダを追加します。先にプロバイダーを選んでください — フォルダはそのプロバイダーだけが解析するので、Gemini 欄に Claude のログを指定するとトークンの帰属が壊れます。追加フォルダは既定の場所に*足すだけ*で、置き換えません。

## プライバシー & 権限

- **オンデバイス優先。** トークン使用量はローカルの Claude Code・Codex・Gemini CLI・Antigravity・OpenCode・Hermes Agent・Cursor・Grok CLI・Copilot CLI・Kiro CLI・Pi Agent・omp・omo・Aside・Kimi Code・Devin CLI データから直接読み取ります。使用量のアップロードも、モデルの推論実行も行いません。アカウントごとに Claude の使用量を分けるため、各設定フォルダの `history.jsonl` からはセッション id とプロンプト時刻だけを読み取ります。プロンプト本文は読まず、Mac の外にも送りません。
- **外部リクエスト。** 本アプリは完全オフラインではありません。14のホストに接続します — `pokeapi.co`・`graphql.pokeapi.co`（種・進化）、`raw.githubusercontent.com`（スプライト）、`api.anthropic.com`（Claude 公式の上限）、`claude.ai`（設定で claude.ai セッションキーを保存した場合の Claude 公式の上限 — そのキーのみ、プロンプトやプロジェクトのパスは送りません）、`cursor.com`（ローカルで Cursor にサインインしている場合の Cursor 使用量サマリー — セッション資格情報のみ、プロンプトやプロジェクトのパスは送りません）、`api2.cursor.sh`（Cursor 公式の月間 included usage — Bearer JWT のみ、IDE ログインと同じ資格情報）、`opencode.ai`（ローカルに OpenCode Go キーが接続されている場合の OpenCode Go 公式上限 — API キーのみ）、`cli-chat-proxy.grok.com`（Grok CLI にログインしている場合の Grok 公式クレジット上限 — アクセストークンのみ）、`cloudcode-pa.googleapis.com`・`daily-cloudcode-pa.googleapis.com`（Antigravity 公式の上限）と `oauth2.googleapis.com`（トークン更新）、`status.claude.com`・`status.openai.com`（障害バナー — 設定でオフ可）。**いずれのリクエストにも使用量ログ・プロンプト・プロジェクトのパスは含まれません** — 送られるのはリクエストそのものだけです（Cursor は Web ダッシュボードと同様に、自分の使用量の行を取得するためセッション Cookie を送信します）。
- **近くの Mac との交換。** 交換画面を開いている間、同じローカルネットワークにあるか、無線で直接つながる近くの Mac を探し、その Mac にトレーナー名とアプリがランダムに作ったデバイス ID を知らせます。トレーナー名の初期値は Mac の名前で、設定で変更できます。差し出したポケモンとそのおやの情報は、両方が確認する前、差し出した時点で相手に送られます。初回は macOS がローカルネットワークへのアクセスを確認します。
- **Keychain（任意）。** Claude OAuth 資格情報は**更新ボタンを押した時のみ**読み取ります（設定、またはポップオーバーの上限行）。自動更新では Keychain に触れないためパスワードのプロンプトは表示されず、`~/.claude/.credentials.json` があれば毎回読み直すので、`/login` でアカウントを切り替えても更新ボタンなしで追従します。トークンはメモリ上にのみ保持し、**アプリ自身の Keychain 項目は作成しません。** 資格情報ファイルが無い場合、上限はキャッシュされたトークンが期限切れになるか更新するまで以前の値のままです。設定でオフにすると上限セクションが非表示になります。Claude アカウントが複数ある場合、更新時にほかの設定フォルダの項目もフォルダごとに1回読み取り、プロンプトを拒否すると残りは尋ねません。
- **ポケモンのデータとアセット** はランタイムに PokéAPI から取得し、`~/Library/Application Support/PokeTokenBarV2/` にのみキャッシュされます。生成された個体値（IV・性別・特性など）は値が変わらないよう、ローカルのパートナーセーブに保存されます。アプリのバイナリおよびリリース成果物にポケモンのアセットは含まれません。

## コントリビューター

大小を問わずあらゆる貢献を歓迎します — ビルド・テスト・プルリクエストの方法は [CONTRIBUTING.ja.md](CONTRIBUTING.ja.md) をご覧ください。

[![Contributors](https://contrib.rocks/image?repo=bbabi0901/PokeTokenBarV2)](https://github.com/bbabi0901/PokeTokenBarV2/graphs/contributors)

## ライセンス & 免責

**MIT** — [LICENSE](LICENSE) を参照。MIT は本プロジェクトの**オリジナルソースコードのみ**を対象とし、アプリを通じてアクセスされる第三者の商標・アートワーク・データに関する権利を付与するものではありません。

PokeTokenBar は**非公式・非商用のファンプロジェクト**です。**任天堂、ゲームフリーク、クリーチャーズ、株式会社ポケモンとの提携・推奨・後援・承認はありません。**「ポケモン（Pokémon）」および関連する名称・キャラクター・画像は、各権利者の商標および著作物であり、本プロジェクトはポケモンの知的財産に対する所有権や権利を一切主張しません。

- **アプリのバイナリおよびリリース成果物にポケモンのアセットは含まれません。** ポケモンの種族データおよびスプライトは、公開されている [PokéAPI](https://pokeapi.co) から**実行時に**取得され、ユーザーの端末にローカルキャッシュされます。PokéAPI 経由で提供されるスプライト画像の権利は各権利者に帰属します。
- 本リポジトリのドキュメント（スクリーンショット/GIF）に表示されるポケモンの画像は、アプリの機能を説明する目的でのみ使用されています。
- 本アプリは**個人的・非商用の利用に限り**無償で提供されます。
- 権利者の方で本プロジェクトに懸念がある場合は、Issue を作成するかメンテナーまでご連絡ください。速やかに対応いたします。

*本プロジェクトは、いかなる保証もなく「現状のまま」提供されます。本免責事項は法的助言ではありません。*
