import XCTest
@testable import PokeTokenBar

/// #139 AC4: items and the egg show the official game texts in ko/en/ja/es/fr/de; pt and ru keep short texts of ours.
/// Source: the issue's "Official item texts" (PokéAPI flavor text). Embedded on purpose, do not edit to match the code.
final class OfficialItemTextScenarioTests: XCTestCase {

    private static let official: [AppLanguage] = [.ko, .en, .ja, .es, .fr, .de]

    /// Item name -> texts in the order of `official`.
    private static let texts: [String: [String]] = [
        "auspicious-armor": [
            "어느 특정 포켓몬을 진화시키는 이상한 갑옷. 축복의 감정이 담겨 있다.",
            "A peculiar set of armor that can make a certain species of Pokémon evolve. Auspicious wishes live within it.",
            "ある特定のポケモンを進化させる不思議なヨロイ。祝いの感情が秘められている。",
            "Curiosa armadura que hace evolucionar a una determinada especie de Pokémon. En su interior alberga sentimientos auspiciosos.",
            "Une armure mystérieuse pouvant faire évoluer un certain Pokémon. Des vœux de bonne fortune y sont enfermés.",
            "Diese sonderbare Rüstung löst bei einem bestimmten Pokémon die Entwicklung aus. Sie ist von einem Glück verheißenden Willen beseelt.",
        ],
        "black-augurite": [
            "조각내면 예리하게 날이 서는 유리 같은 성질을 띠는 검은 돌. 어떤 포켓몬이 좋아하는 물건이다.",
            "A glassy black stone that produces a sharp cutting edge when split. It’s loved by a certain Pokémon.",
            "割るとするどい切れ味を持つガラスに似た性質の黒い石。あるポケモンが好んでいる。",
            "Piedra negra que posee cualidades similares a las del cristal y cuyos bordes son muy afilados al partirse. Le encanta a cierto Pokémon.",
            "Lorsqu’on brise cette pierre noire semblable à du verre, on obtient des éclats très coupants. Elle est appréciée d’un certain Pokémon.",
            "Ein glasähnlicher schwarzer Stein, der scharfe Kanten aufweist, wenn er zerbricht. Das Lieblingsstück eines bestimmten Pokémon.",
        ],
        "chipped-pot": [
            "어느 특정 포켓몬을 진화시키는 이상한 포트. 이가 빠졌지만 차는 맛있어진다.",
            "A peculiar teapot that can make a certain species of Pokémon evolve. It may be chipped, but tea poured from it is delicious.",
            "ある特定のポケモンを進化させる不思議なポット。欠けているがお茶はおいしくなる。",
            "Curiosa tetera que hace evolucionar a una determinada especie de Pokémon. Pese a estar rota, sirve un té exquisito.",
            "Un récipient mystérieux pouvant faire évoluer un certain Pokémon. Il est ébréché, mais on y fait du bon thé.",
            "Diese sonderbare Kanne löst bei einem bestimmten Pokémon die Entwicklung aus. Sie weist zwar Löcher auf, aber das wirkt sich nicht negativ auf den Tee aus.",
        ],
        "cracked-pot": [
            "어느 특정 포켓몬을 진화시키는 이상한 포트. 깨졌지만 차는 맛있어진다.",
            "A peculiar teapot that can make a certain species of Pokémon evolve. It may be cracked, but tea poured from it is delicious.",
            "ある特定のポケモンを進化させる不思議なポット。割れているがお茶はおいしくなる。",
            "Curiosa tetera que hace evolucionar a una determinada especie de Pokémon. Pese a estar agrietada, sirve un té exquisito.",
            "Un récipient mystérieux pouvant faire évoluer un certain Pokémon. Il est abîmé, mais on y fait du bon thé.",
            "Diese sonderbare Kanne löst bei einem bestimmten Pokémon die Entwicklung aus. Sie weist zwar Risse auf, aber das wirkt sich nicht negativ auf den Tee aus.",
        ],
        "dawn-stone": [
            "어느 특정 포켓몬을 진화시키는 이상한 돌. 눈동자처럼 아름답다.",
            "A peculiar stone that can make certain species of Pokémon evolve. It sparkles like a glittering eye.",
            "ある特定のポケモンを進化させる不思議な石。ひとみのようにまばゆい。",
            "Curiosa piedra que hace evolucionar a determinadas especies de Pokémon. Brilla como un lucero.",
            "Une pierre étrange qui fait évoluer certaines espèces de Pokémon. Elle brille comme un œil.",
            "Dieser besondere Stein löst bei bestimmten Pokémon die Entwicklung aus. Er glitzert hübsch.",
        ],
        "deep-sea-scale": [
            "진주몽에게 지니게 하면 특수방어가 올라가는 비늘. 연한 분홍색으로 빛난다.",
            "An item to be held by Clamperl. This scale shines with a faint pink and boosts Clamperl’s Sp. Def stat.",
            "パールルに持たせると特防があがるウロコ。うすいピンク色に光る。",
            "Tiene un débil brillo rosado y aumenta la Defensa Especial. Debe llevarla Clamperl.",
            "Objet à faire tenir à Coquiperl. Une écaille de couleur rose qui augmente sa Défense Spéciale.",
            "Ein Item, das von Perlu getragen werden kann. Es schimmert pink und erhöht die Spezial-Verteidigung.",
        ],
        "deep-sea-tooth": [
            "진주몽에게 지니게 하면 특수공격이 올라가는 이빨. 날카롭고 은색으로 빛난다.",
            "An item to be held by Clamperl. This fang gleams a sharp silver and boosts Clamperl’s Sp. Atk stat.",
            "パールルに持たせると特攻があがるキバ。鋭く銀色に光る。",
            "Tiene el brillo afilado de la plata y aumenta el Ataque Especial. Debe llevarlo Clamperl.",
            "Objet à faire tenir à Coquiperl. Une dent de couleur argent qui augmente son Attaque Spéciale.",
            "Ein Item, das von Perlu getragen werden kann. Es schimmert silbern und erhöht den Spezial-Angriff.",
        ],
        "dragon-scale": [
            "단단하고 튼튼한 비늘. 드래곤타입의 포켓몬이 지니고 있는 경우가 있다.",
            "A very tough and inflexible scale. Dragon-type Pokémon may be holding this item when caught.",
            "硬くて丈夫なウロコ。ドラゴンタイプのポケモンが持っていることがある。",
            "Una gruesa y resistente escama que a veces llevan los Pokémon de tipo Dragón.",
            "Une écaille épaisse et dure, parfois tenue par les Pokémon de type Dragon.",
            "Eine dicke und starke Haut. Drachen-Pokémon tragen dieses Item eventuell bei sich.",
        ],
        "dubious-disc": [
            "안에 괴상한 정보가 가득한 투명한 기계다. 어떤 포켓몬이 좋아하는 물건이다.",
            "A transparent device overflowing with dubious data. It’s loved by a certain Pokémon.",
            "なかに怪しい情報がつまった透明な機械。あるポケモンが好んでいる。",
            "Dispositivo transparente que contiene datos misteriosos. Cierto Pokémon lo adora.",
            "Un appareil transparent rempli de données douteuses. Apprécié d’un certain Pokémon.",
            "Ein durchsichtiges Gerät. Es enthält dubiose Daten. Das Lieblingsstück eines bestimmten Pokémon.",
        ],
        "dusk-stone": [
            "어느 특정 포켓몬을 진화시키는 이상한 돌. 칠흑처럼 어둡다.",
            "A peculiar stone that can make certain species of Pokémon evolve. It holds dark shadows within it.",
            "ある特定のポケモンを進化させる不思議な石。やみのように暗い。",
            "Curiosa piedra que hace evolucionar a determinadas especies de Pokémon. Es oscura como la noche.",
            "Une pierre étrange qui fait évoluer certaines espèces de Pokémon. Elle est sombre comme une nuit sans lune.",
            "Dieser besondere Stein löst bei bestimmten Pokémon die Entwicklung aus. Er ist sehr düster.",
        ],
        "electirizer": [
            "엄청난 전기의 에너지가 비축되어 있는 상자. 어떤 포켓몬이 좋아하는 물건이다.",
            "A box packed with a tremendous amount of electric energy. It’s loved by a certain Pokémon.",
            "とてつもない電気のエネルギーが蓄えられている箱。あるポケモンが好んでいる。",
            "Este dispositivo contiene una gran cantidad de energía eléctrica. Cierto Pokémon lo adora.",
            "Une boîte remplie d’une énorme quantité d’énergie électrique. Appréciée d’un certain Pokémon.",
            "Eine Schachtel mit elektrischer Energie. Das Lieblingsstück eines bestimmten Pokémon.",
        ],
        "everstone": [
            "포켓몬에게 지니게 하면 지닌 동안에는 진화하지 않게 되는 이상한 돌.",
            "An item to be held by a Pokémon. A Pokémon holding this peculiar stone is prevented from evolving.",
            "ポケモンに持たせるとそのあいだ進化しなくなる不思議な石。",
            "El Pokémon que lleva esta piedra mágica no evoluciona.",
            "Objet à tenir. Une pierre étrange empêchant l’évolution.",
            "Ein Item zum Tragen. Es bewirkt einen Entwicklungsstopp.",
        ],
        "exp-share": [
            "스위치를 켜면 지닌 포켓몬 모두가 경험치를 받을 수 있는 장치.",
            "Turning on this special device will allow all the Pokémon on your team to share in Exp. Points gained.",
            "スイッチをいれると手持ちのポケモンすべてが経験値をもらえる装置。",
            "Al activar el dispositivo, todos los Pokémon de tu equipo ganan puntos de experiencia tras los combates.",
            "Objet à activer. Il permet de faire gagner des Points d’Expérience à tous les Pokémon de l’équipe.",
            "Solange der EP-Teiler angeschaltet ist, erhält jedes Team-Pokémon nach einem Sieg Erfahrungspunkte.",
        ],
        "fire-stone": [
            "어느 특정 포켓몬을 진화시키는 이상한 돌. 주황색을 띠고 있다.",
            "A peculiar stone that can make certain species of Pokémon evolve. It has a fiery orange heart.",
            "ある特定のポケモンを進化させる不思議な石。だいだい色をしている。",
            "Curiosa piedra que hace evolucionar a determinadas especies de Pokémon. Es amarilla con una marca naranja.",
            "Une pierre étrange qui fait évoluer certaines espèces de Pokémon. Elle est jaune et orange.",
            "Dieser besondere Stein löst bei bestimmten Pokémon die Entwicklung aus. Er schimmert in den Farben Orange und Gelb.",
        ],
        "galarica-cuff": [
            "가라두구가지를 엮어서 만든 팔찌. 가라르지방의 야돈에게 채워 주면 기뻐한다.",
            "A cuff made from woven-together Galarica Twigs. Giving it to a Galarian Slowpoke makes the Pokémon very happy.",
            "ガラナツのえだを編み込んだブレスレット。ガラル地方のヤドンにつけてあげると喜ぶ。",
            "Un brazalete hecho de Ramas de Galanuez trenzadas. Los Slowpoke de Galar se ponen contentísimos si lo reciben como regalo.",
            "Un bracelet confectionné à partir de Branches Galanoa. Les Ramoloss de Galar adorent en porter.",
            "Ein Armreif, der aus Galarnuss-Zweigen gewoben wird. Galar-Flegmon freuen sich, wenn sie diesen anlegen dürfen.",
        ],
        "galarica-wreath": [
            "가라두구가지를 엮어서 만든 머리 장식. 가라르지방의 야돈에게 씌워 주면 기뻐한다.",
            "A wreath made from woven-together Galarica Twigs. Placing it on the head of a Galarian Slowpoke makes the Pokémon very happy.",
            "ガラナツのえだを編み込んだ冠。ガラル地方のヤドンにかぶせてあげると喜ぶ。",
            "Una corona hecha de Ramas de Galanuez trenzadas. Los Slowpoke de Galar se ponen contentísimos cuando la llevan puesta.",
            "Une couronne confectionnée à partir de Branches Galanoa. Les Ramoloss de Galar adorent en porter.",
            "Ein Kranz, der aus Galarnuss-Zweigen gewoben wird. Galar-Flegmon freuen sich, wenn sie diesen tragen dürfen.",
        ],
        "ice-stone": [
            "어느 특정 포켓몬을 진화시키는 이상한 돌. 눈송이 무늬가 있다.",
            "A peculiar stone that can make certain species of Pokémon evolve. It has a snowflake pattern in it.",
            "ある特定のポケモンを進化させる不思議な石。雪の模様がある。",
            "Curiosa piedra que hace evolucionar a determinadas especies de Pokémon. Presenta motivos que recuerdan a los cristales de hielo.",
            "Une pierre étrange qui fait évoluer certaines espèces de Pokémon. Un flocon de neige semble dessiné dessus.",
            "Dieser besondere Stein löst bei bestimmten Pokémon die Entwicklung aus. Er hat ein Schneeflockenmuster.",
        ],
        "kings-rock": [
            "지니게 하면 공격하여 데미지를 주었을 때 상대를 풀죽게 만들 때가 있다.",
            "An item to be held by a Pokémon. It may cause the target to flinch whenever the holder successfully inflicts damage on them with an attack.",
            "持たせると攻撃してダメージを与えたときに相手をひるませることがある。",
            "El Pokémon que la lleva puede amedrentar al objetivo al que inflige daño con un ataque.",
            "Objet à tenir. Peut apeurer l’ennemi lorsque le porteur lui inflige des dégâts.",
            "Ein Item zum Tragen. Trifft der Träger das Ziel mit einem Angriff, der Schaden verursacht, schreckt es eventuell zurück.",
        ],
        "leaf-stone": [
            "어느 특정 포켓몬을 진화시키는 이상한 돌. 잎사귀 무늬가 있다.",
            "A peculiar stone that can make certain species of Pokémon evolve. It has an unmistakable leaf pattern.",
            "ある特定のポケモンを進化させる不思議な石。葉っぱの模様がある。",
            "Curiosa piedra que hace evolucionar a determinadas especies de Pokémon. Tiene grabada una hoja.",
            "Une pierre étrange qui fait évoluer certaines espèces de Pokémon. Une feuille est dessinée dessus.",
            "Dieser besondere Stein löst bei bestimmten Pokémon die Entwicklung aus. Er hat ein Blattmuster.",
        ],
        "magmarizer": [
            "엄청난 마그마의 에너지가 비축되어 있는 상자. 어떤 포켓몬이 좋아하는 물건이다.",
            "A box packed with a tremendous amount of magma energy. It’s loved by a certain Pokémon.",
            "とてつもないマグマのエネルギーが蓄えられている箱。あるポケモンが好んでいる。",
            "Este dispositivo contiene una enorme cantidad de energía magmática. Cierto Pokémon lo adora.",
            "Une boîte remplie d’une énorme quantité d’énergie magmatique. Appréciée d’un certain Pokémon.",
            "Eine Schachtel mit Magma-Energie. Das Lieblingsstück eines bestimmten Pokémon.",
        ],
        "malicious-armor": [
            "어느 특정 포켓몬을 진화시키는 이상한 갑옷. 저주의 감정이 담겨 있다.",
            "A peculiar set of armor that can make a certain species of Pokémon evolve. Malicious will lurks within it.",
            "ある特定のポケモンを進化させる不思議なヨロイ。呪いの感情が秘められている。",
            "Curiosa armadura que hace evolucionar a una determinada especie de Pokémon. En su interior alberga sentimientos de rencor.",
            "Une armure mystérieuse pouvant faire évoluer un certain Pokémon. Une grande rancune y est enfermée.",
            "Diese sonderbare Rüstung löst bei einem bestimmten Pokémon die Entwicklung aus. Sie ist von einem verfluchten Willen beseelt.",
        ],
        "masterpiece-teacup": [
            "어느 특정 포켓몬을 진화시키는 이상한 찻잔. 이가 빠졌지만 차는 맛있어진다.",
            "A peculiar teacup that can make a certain species of Pokémon evolve. It may be chipped, but tea drunk from it is delicious.",
            "ある特定のポケモンを進化させる不思議な茶碗。欠けているがお茶はおいしくなる。",
            "Curioso cuenco que hace evolucionar a una determinada especie de Pokémon. Pese a estar roto, hace que el té sepa exquisito.",
            "Un bol à thé mystérieux qui permet de faire évoluer une certaine espèce de Pokémon. Il est ébréché, mais on y fait du bon thé.",
            "Diese sonderbare Teeschale löst bei einem bestimmten Pokémon die Entwicklung aus. Sie weist zwar Löcher auf, aber das wirkt sich nicht negativ auf den Tee aus.",
        ],
        "metal-alloy": [
            "어느 특정 포켓몬을 진화시키는 이상한 금속. 여러 겹으로 겹쳐져 있다.",
            "A peculiar metal that can make certain species of Pokémon evolve. It is composed of many layers.",
            "ある特定のポケモンを進化させる不思議な金属。いくつもの層が重なっている。",
            "Curioso metal que hace evolucionar a una determinada especie de Pokémon. Está formado por distintas capas.",
            "Un morceau de métal étrange qui permet de faire évoluer une certaine espèce de Pokémon. Il est composé de plusieurs couches.",
            "Dieses besondere Metall löst bei einem bestimmten Pokémon die Entwicklung aus. Es besteht aus einer Vielzahl an übereinanderliegenden Schichten.",
        ],
        "metal-coat": [
            "유연함과 단단함을 고루 갖춘 특수한 금속 장막. 어떤 포켓몬이 좋아하는 물건이다.",
            "A special metallic coating that is simultaneously strong and flexible. It’s loved by certain Pokémon.",
            "柔らかさと硬さをあわせもつ特殊な金属の膜。あるポケモンが好んでいる。",
            "Película metálica resistente a la par que maleable. Cierto Pokémon la adora.",
            "Une pellicule d’un métal particulier, mariant souplesse et robustesse. Appréciée d’un certain Pokémon.",
            "Eine besondere Metallbeschichtung, die sowohl nachgiebig als auch robust ist. Das Lieblingsstück eines bestimmten Pokémon.",
        ],
        "moon-stone": [
            "어느 특정 포켓몬을 진화시키는 이상한 돌. 밤하늘처럼 까맣다.",
            "A peculiar stone that can make certain species of Pokémon evolve. It is dark like the night sky.",
            "ある特定のポケモンを進化させる不思議な石。夜空のように黒い。",
            "Curiosa piedra que hace evolucionar a determinadas especies de Pokémon. Es oscura como el cielo nocturno.",
            "Une pierre étrange qui fait évoluer certaines espèces de Pokémon. Elle est sombre comme la nuit.",
            "Dieser besondere Stein löst bei bestimmten Pokémon die Entwicklung aus. Er ist dunkel wie die Nacht.",
        ],
        "oval-stone": [
            "어느 특정 포켓몬을 진화시키는 이상한 돌. 구슬처럼 둥글다.",
            "A peculiar stone that can make a certain species of Pokémon evolve. It is round and smooth.",
            "ある特定のポケモンを進化させる不思議な石。たまのようにまるい。",
            "Curiosa piedra que hace evolucionar a una determinada especie de Pokémon. Tiene forma de huevo.",
            "Une pierre étrange qui fait évoluer certaines espèces de Pokémon. Elle a la forme d’un œuf.",
            "Dieser besondere Stein löst bei bestimmten Pokémon die Entwicklung aus. Er ist eiförmig.",
        ],
        "peat-block": [
            "진흙 같은 석탄 덩어리. 말리면 연료로도 쓸 수 있다. 어떤 포켓몬이 좋아하는 물건이다.",
            "A block of muddy material that can be used as fuel for burning when it is dried. It’s loved by a certain Pokémon.",
            "泥のような石炭のかたまり。乾かすことで燃料としても使える。あるポケモンが好んでいる。",
            "Pedrusco de carbón que se asemeja al lodo y que se puede emplear como combustible tras secarse. Le encanta a cierto Pokémon.",
            "Un Bloc de Tourbe similaire à de la boue qu’on peut utiliser comme combustible une fois séché. Il est apprécié d’un certain Pokémon.",
            "Ein schlammähnlicher Klumpen, der getrocknet als Brennmaterial genutzt werden kann. Das Lieblingsstück eines bestimmten Pokémon.",
        ],
        "prism-scale": [
            "어느 특정 포켓몬을 진화시키는 이상한 비늘. 무지갯빛으로 빛나고 있다.",
            "A mysterious scale that causes a certain Pokémon to evolve. It shines with a beautiful iridescence.",
            "ある特定のポケモンを進化させる不思議なウロコ。にじ色に輝いている。",
            "Curiosa escama que hace evolucionar a cierto Pokémon. Brilla con los colores del arcoíris.",
            "Une écaille étrange qui fait évoluer une certaine espèce de Pokémon. Elle a une couleur arc-en-ciel.",
            "Diese sonderbare Schuppe löst bei einem bestimmten Pokémon die Entwicklung aus. Sie funkelt in den Farben des Regenbogens.",
        ],
        "protector": [
            "무언가의 프로텍터. 매우 단단하고 무겁다. 어떤 포켓몬이 좋아하는 물건이다.",
            "A protective item of some sort. It is extremely stiff and heavy. It’s loved by a certain Pokémon.",
            "なにかのプロテクター。とても硬くて重い。あるポケモンが好んでいる。",
            "Dispositivo de protección muy pesado. Cierto Pokémon lo adora.",
            "Un objet protecteur très dur et très lourd. Apprécié d’un certain Pokémon.",
            "Ein schützendes Item. Steif und schwer. Das Lieblingsstück eines bestimmten Pokémon.",
        ],
        "razor-claw": [
            "무엇이든 베어 버릴 것 같은 날카롭고 뾰족한 손톱. 어떤 포켓몬이 좋아하는 물건이다.",
            "A sharp and pointed claw that seems as though it might be able to cut through anything at all. It’s loved by a certain Pokémon.",
            "あらゆるものを切り裂けそうな鋭くとがったツメ。あるポケモンが好んでいる。",
            "Afilada garra que parece capaz cortar cualquier objeto. Cierto Pokémon la adora.",
            "Une griffe particulièrement tranchante et pointue qui semble capable de lacérer n’importe quoi. Appréciée d’un certain Pokémon.",
            "Eine scharfe Klaue, die aussieht, als könne sie alles durchschneiden. Das Lieblingsstück eines bestimmten Pokémon.",
        ],
        "razor-fang": [
            "무엇이든 꿰뚫을 것 같은 날카롭고 뾰족한 이빨. 어떤 포켓몬이 좋아하는 물건이다.",
            "A sharp and pointed fang that seems as though it might be able to pierce straight through anything at all. It’s loved by a certain Pokémon.",
            "あらゆるものに突き刺さりそうな鋭くとがったキバ。あるポケモンが好んでいる。",
            "Afilado colmillo que parece capaz de atravesar cualquier superficie. Cierto Pokémon lo adora.",
            "Un croc particulièrement tranchant et pointu qui semble capable de percer n’importe quoi. Apprécié d’un certain Pokémon.",
            "Ein scharfer Fangzahn, der aussieht, als könne er alles durchbohren. Das Lieblingsstück eines bestimmten Pokémon.",
        ],
        "reaper-cloth": [
            "무섭고 강한 영력이 담겨 있는 천. 어떤 포켓몬이 좋아하는 물건이다.",
            "A cloth imbued with horrifyingly strong spiritual energy. It’s loved by a certain Pokémon.",
            "おそろしく強い霊力がこめられている布。あるポケモンが好んでいる。",
            "Tela imbuida de una energía espiritual muy potente. Cierto Pokémon la adora.",
            "Un tissu imprégné d’une énergie spirituelle horriblement puissante. Apprécié d’un certain Pokémon.",
            "Ein Stoffumhang mit geistiger Energie. Das Lieblingsstück eines bestimmten Pokémon.",
        ],
        "sachet": [
            "살짝 강렬한 향기가 나는 향료를 채운 주머니. 어떤 포켓몬이 좋아하는 물건이다.",
            "A sachet filled with fragrant perfumes that are just slightly overwhelming. Yet it’s loved by a certain Pokémon.",
            "ちょっときつめの香りをだす香料を詰めた袋。あるポケモンが好んでいる。",
            "Un saquito lleno de sustancias aromáticas cuyo perfume resulta abrumador. Cierto Pokémon lo adora.",
            "Un sachet d’herbes et d’épices, au parfum trop marqué pour beaucoup, mais néanmoins apprécié d’un certain Pokémon.",
            "Ein mit Parfüm gefüllter Beutel, der einen penetranten Duft verströmt. Das Lieblingsstück eines bestimmten Pokémon.",
        ],
        "shiny-charm": [
            "지니고 있으면 빛나는 포켓몬과 만나기 쉬워진다고 전해지는 이상하고 매우 반짝이는 부적.",
            "Having one of these mysterious shining charms makes it more likely you’ll encounter Shiny Pokémon in the wild.",
            "持っているとひかるポケモンと出会いやすくなるといわれる不思議でひかりかがやくおまもり。",
            "Misterioso amuleto brillante que aumenta la probabilidad de encontrar Pokémon variocolor.",
            "Un mystérieux charme scintillant qui facilite la rencontre avec les Pokémon chromatiques.",
            "Ein mysteriöser, schillernder Glücksbringer, der die Wahrscheinlichkeit erhöht, Schillernde Pokémon zu finden.",
        ],
        "shiny-stone": [
            "어느 특정 포켓몬을 진화시키는 이상한 돌. 빛처럼 눈부시다.",
            "A peculiar stone that can make certain species of Pokémon evolve. It shines with a dazzling light.",
            "ある特定のポケモンを進化させる不思議な石。ひかりのようにまぶしい。",
            "Curiosa piedra que hace evolucionar a determinadas especies de Pokémon. Tiene un brillo espectacular.",
            "Une pierre étrange qui fait évoluer certaines espèces de Pokémon. Elle brille d’une lumière aveuglante.",
            "Dieser besondere Stein löst bei bestimmten Pokémon die Entwicklung aus. Er leuchtet hell.",
        ],
        "sun-stone": [
            "어느 특정 포켓몬을 진화시키는 이상한 돌. 태양처럼 빨갛다.",
            "A peculiar stone that can make certain species of Pokémon evolve. It burns as red as the evening sun.",
            "ある特定のポケモンを進化させる不思議な石。太陽のように赤い。",
            "Curiosa piedra que hace evolucionar a determinadas especies de Pokémon. Es roja como el núcleo del sol.",
            "Une pierre étrange qui fait évoluer certaines espèces de Pokémon. Elle est rouge comme le soleil couchant.",
            "Dieser besondere Stein löst bei bestimmten Pokémon die Entwicklung aus. Er ist rot wie die Abendsonne.",
        ],
        "sweet-apple": [
            "어느 특정 포켓몬을 진화시키는 이상한 사과. 엄청나게 달다.",
            "A peculiar apple that can make a certain species of Pokémon evolve. It’s exceptionally sweet.",
            "ある特定のポケモンを進化させる不思議なりんご。とにかく甘い。",
            "Curiosa manzana, de sabor particularmente dulce, que hace evolucionar a una determinada especie de Pokémon.",
            "Une pomme mystérieuse très sucrée qui permet de faire évoluer un certain Pokémon.",
            "Dieser sonderbare Apfel löst bei einem bestimmten Pokémon die Entwicklung aus. Er schmeckt sehr süß.",
        ],
        "syrupy-apple": [
            "어느 특정 포켓몬을 진화시키는 이상한 사과. 엄청나게 꿀맛이다.",
            "A peculiar apple that can make a certain species of Pokémon evolve. It’s exceptionally syrupy.",
            "ある特定のポケモンを進化させる不思議なりんご。とにかく蜜入り。",
            "Curiosa manzana, de sabor particularmente meloso, que hace evolucionar a una determinada especie de Pokémon.",
            "Une pomme mystérieuse pleine de nectar qui permet de faire évoluer une certaine espèce de Pokémon.",
            "Dieser sonderbare Apfel löst bei einem bestimmten Pokémon die Entwicklung aus. Er ist sehr saftig.",
        ],
        "tart-apple": [
            "어느 특정 포켓몬을 진화시키는 이상한 사과. 엄청나게 새콤하다.",
            "A peculiar apple that can make a certain species of Pokémon evolve. It’s exceptionally tart.",
            "ある特定のポケモンを進化させる不思議なりんご。とにかく酸っぱい。",
            "Curiosa manzana, de sabor particularmente ácido, que hace evolucionar a una determinada especie de Pokémon.",
            "Une pomme mystérieuse très acide qui permet de faire évoluer un certain Pokémon.",
            "Dieser sonderbare Apfel löst bei einem bestimmten Pokémon die Entwicklung aus. Er schmeckt sehr sauer.",
        ],
        "thunder-stone": [
            "어느 특정 포켓몬을 진화시키는 이상한 돌. 천둥번개 무늬가 있다.",
            "A peculiar stone that can make certain species of Pokémon evolve. It has a distinct thunderbolt pattern.",
            "ある特定のポケモンを進化させる不思議な石。稲妻の模様がある。",
            "Curiosa piedra que hace evolucionar a determinadas especies de Pokémon. Tiene grabado un rayo.",
            "Une pierre étrange qui fait évoluer certaines espèces de Pokémon. Un éclair est dessiné dessus.",
            "Dieser besondere Stein löst bei bestimmten Pokémon die Entwicklung aus. Er hat ein Blitzmuster.",
        ],
        "unremarkable-teacup": [
            "어느 특정 포켓몬을 진화시키는 이상한 찻잔. 깨졌지만 차는 맛있어진다.",
            "A peculiar teacup that can make a certain species of Pokémon evolve. It may be cracked, but tea drunk from it is delicious.",
            "ある特定のポケモンを進化させる不思議な茶碗。割れているがお茶はおいしくなる。",
            "Curioso cuenco que hace evolucionar a una determinada especie de Pokémon. Pese a estar agrietado, hace que el té sepa exquisito.",
            "Un bol à thé mystérieux qui permet de faire évoluer une certaine espèce de Pokémon. Il est abîmé, mais on y fait du bon thé.",
            "Diese sonderbare Teeschale löst bei einem bestimmten Pokémon die Entwicklung aus. Sie weist zwar Risse auf, aber das wirkt sich nicht negativ auf den Tee aus.",
        ],
        "up-grade": [
            "안에 여러 가지 정보가 가득한 투명한 기계다. 어떤 포켓몬이 좋아하는 물건이다.",
            "A transparent device somehow filled with all sorts of data. It’s loved by a certain Pokémon.",
            "中にいろんな情報がつまった透明な機械。あるポケモンが好んでいる。",
            "Peculiar dispositivo que contiene todo tipo de datos. Cierto Pokémon lo adora.",
            "Un dispositif transparent rempli de données diverses et variées. Apprécié d’un certain Pokémon.",
            "Ein durchsichtiges Gerät. Es enthält alle möglichen Daten. Hergestellt von der Silph Company. Das Lieblingsstück eines bestimmten Pokémon.",
        ],
        "water-stone": [
            "어느 특정 포켓몬을 진화시키는 이상한 돌. 투명한 푸른색을 띠고 있다.",
            "A peculiar stone that can make certain species of Pokémon evolve. It is the clear blue of a deep pool.",
            "ある特定のポケモンを進化させる不思議な石。澄んだ水色をしている。",
            "Curiosa piedra que hace evolucionar a determinadas especies de Pokémon. Es de color azul.",
            "Une pierre étrange qui fait évoluer certaines espèces de Pokémon. Elle est de couleur bleue.",
            "Dieser besondere Stein löst bei bestimmten Pokémon die Entwicklung aus. Er schimmert hellblau.",
        ],
        "whipped-dream": [
            "풍성하게 거품을 낸 살짝 달콤한 크림. 어떤 포켓몬이 좋아하는 물건이다.",
            "A soft and sweet treat made of fluffy, puffy, whipped, and whirled cream. It’s loved by a certain Pokémon.",
            "ふんわりふわふわに泡立てたほんのり甘いクリーム。あるポケモンが好んでいる。",
            "Un dulce a base de suave y esponjosa nata montada. Cierto Pokémon lo adora.",
            "Une crème sucrée qui fond dans la bouche, légère comme un nuage. Elle est appréciée d’un certain Pokémon.",
            "Ein lockeres, leicht süßliches Häubchen aus Schlagsahne. Das Lieblingsstück eines bestimmten Pokémon.",
        ],
    ]

    private static let egg = [
        "이상한 모양의 알. 어떤 알인지 모른다.",
        "An Egg with a mysterious pattern on it. What is in the Egg is unknown.",
        "不思議なもようのタマゴ。なんのタマゴかわからない。",
        "Misterioso Huevo con dibujos. Nadie sabe qué contiene.",
        "Un Œuf étrange. Personne ne sait ce qu’il contient.",
        "Ein seltsam gemustertes Ei. Sein Inhalt liegt im Dunkeln.",
    ]

    /// The four items that add one sentence saying when they work, with its exact Korean.
    private static let additions: [EvolutionItem: String] = [
        .ovalStone: "대표 포켓몬이 지니고 낮에 레벨이 오르면 진화한다.",
        .razorClaw: "대표 포켓몬이 지니고 밤에 레벨이 오르면 진화한다.",
        .razorFang: "대표 포켓몬이 지니고 밤에 레벨이 오르면 진화한다.",
        .peatBlock: "보름달 밤에 링곰을 진화시킨다.",
    ]

    /// Every described item: the evolution items and the two shop items, by the official item name.
    private static func descriptions(_ l: L) -> [String: String] {
        var all = Dictionary(uniqueKeysWithValues: EvolutionItem.allCases.map { ($0.rawValue, l.evolutionItemDescription($0)) })
        all["shiny-charm"] = l.itemDescription(.shinyCharm)
        all["exp-share"] = l.itemDescription(.expShare)
        return all
    }

    func test_GivenEveryItemWithoutAnAddition_WhenReadingInTheSixOfficialLanguages_ThenItIsTheOfficialTextWordForWord() {
        XCTAssertEqual(Set(Self.texts.keys), Set(Self.descriptions(L(.ko)).keys), "an item has no official text")
        let added = Set(Self.additions.keys.map(\.rawValue))
        for (column, language) in Self.official.enumerated() {
            for (item, shown) in Self.descriptions(L(language)) where !added.contains(item) {
                XCTAssertEqual(shown, Self.texts[item]?[column], "\(language).\(item)")
            }
        }
    }

    func test_GivenTheFourItemsWithACondition_WhenReading_ThenTheOfficialTextIsFollowedByExactlyOneSentence() {
        for (column, language) in Self.official.enumerated() {
            let l = L(language)
            var added: [EvolutionItem: String] = [:]
            for (item, korean) in Self.additions {
                let shown = l.evolutionItemDescription(item)
                let base = Self.texts[item.rawValue]![column]
                if language == .ko {
                    XCTAssertEqual(shown, "\(base) \(korean)", "\(item)")
                    continue
                }
                XCTAssertTrue(shown.hasPrefix(base), "\(language).\(item): \(shown)")
                let rest = shown.dropFirst(base.count).trimmingCharacters(in: .whitespaces)
                XCTAssertEqual(rest.matches(of: /。|[.!?](?=\s+\p{Lu}|\s*$)/).count, 1, "\(language).\(item) adds: \(rest)")
                added[item] = rest
            }
            guard language != .ko else { continue }
            // Day (Oval Stone), night (Razor Claw and Fang) and full moon (Peat Block) say different things.
            let three = [added[.ovalStone], added[.razorClaw], added[.peatBlock]]
            XCTAssertEqual(Set(three).count, 3, "\(language): \(three)")
            XCTAssertEqual(added[.razorClaw], added[.razorFang], "\(language): both work at night")
        }
    }

    func test_GivenTheSixOfficialLanguages_WhenReadingEveryItem_ThenNoTwoShareADescription() {
        for language in Self.official {
            let shown = Self.descriptions(L(language))
            let shared = Dictionary(grouping: shown.keys, by: { shown[$0]! }).values.filter { $0.count > 1 }
            XCTAssertEqual(shared.map { $0.sorted() }, [], "\(language)")
        }
    }

    func test_GivenPortugueseOrRussian_WhenReadingAnItem_ThenItHasItsOwnTextAndTheKindsDiffer() {
        let english = Self.descriptions(L(.en))
        let kinds: [EvolutionItem] = [.fireStone, .metalCoat, .ovalStone, .everstone, .peatBlock]
        for language in [AppLanguage.pt, .ru] {
            let l = L(language)
            for (item, shown) in Self.descriptions(l) {
                XCTAssertFalse(shown.isEmpty, "\(language).\(item)")
                XCTAssertNotEqual(shown, english[item], "\(language).\(item)")
            }
            XCTAssertEqual(Set(kinds.map(l.evolutionItemDescription)).count, kinds.count, "\(language)")
        }
    }

    func test_GivenTheEgg_WhenReadingItsDescription_ThenItIsTheOfficialMysteryEggText() {
        for (column, language) in Self.official.enumerated() {
            XCTAssertEqual(L(language).eggDescription(nil), Self.egg[column], "\(language)")
        }
        for language in [AppLanguage.pt, .ru] {
            let shown = L(language).eggDescription(nil)
            XCTAssertFalse(shown.isEmpty, "\(language)")
            XCTAssertNotEqual(shown, L(.en).eggDescription(nil), "\(language)")
        }
    }

    func test_GivenTheExpShare_WhenReadingItsDescriptionInEveryLanguage_ThenItMentionsNeitherEggsNorLevel100() {
        let egg: [AppLanguage: String] = [.ko: "알(?![아았])", .en: "(?i)\\beggs?\\b", .ja: "タマゴ", .es: "(?i)\\bhuevos?\\b",
                                          .fr: "(?i)œufs?", .pt: "(?i)\\bovos?\\b", .de: "\\bEi(er)?\\b|-Ei", .ru: "(?i)яйц|яиц"]
        for language in AppLanguage.allCases {
            let text = L(language).itemDescription(.expShare)
            XCTAssertFalse(text.contains("100"), "\(language): \(text)")
            XCTAssertNil(text.range(of: egg[language]!, options: .regularExpression), "\(language): \(text)")
        }
    }
}
