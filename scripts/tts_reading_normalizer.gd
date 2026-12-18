class_name TTSReadingNormalizer
extends RefCounted
## Converts kanji, classical phrases, and historical kana that Japanese TTS engines
## frequently mispronounce into hiragana before passing text to TTS, and segments
## poems into phrase-aware chunks matching each genre's traditional meter
## (Kanshi: line/couplet, Waka: 5-7-5-7-7, Haiku & Senryu: 5-7-5).
## On-screen display text is never modified.

# Phrase / word replacements for Kanshi kakikudashi-bun (漢詩書き下し文)
const _KANSHI_RAW := [
	# Classic Kanshi verified mispronunciations & classical readings
	["疑うらくは是れ", "うたがうらくはこれ"],
	["頭を挙げて", "こうべをあげて"],
	["頭を低れて", "こうべをたれて"],
	["山月を望み", "さんげつをのぞみ"],
	["故郷を思う", "こきょうをおもう"],
	["牀前", "しょうぜん"],
	["明月を看る", "めいげつをみる"],
	["暁を覚えず", "あかつきをおぼえず"],
	["処処", "しょしょ"],
	["啼鳥を聞く", "ていちょうをきく"],
	["夜来", "やらい"],
	["花落つること", "はなおつること"],
	["知んぬ多少ぞ", "しんぬ、たしょうぞ"],
	["山河在り", "さんがあり"],
	["城春にして", "しろはるにして"],
	["草木深し", "そうもくふかし"],
	["涙を濺ぎ", "なみだをそそぎ"],
	["江碧にして", "こうへきにして"],
	["鳥逾いよ白く", "とりいよいよしろく"],
	["花燃えんと欲す", "はなもえんとほっす"],
	["今春", "こんしゅん"],
	["看すみす又過ぐ", "みすみす、またすぐ"],
	["何れの日か", "いずれのひか"],
	["是れ帰年ならん", "これ、きねんならん"],
	["朝に辞す", "あしたにじす"],
	["白帝", "はくてい"],
	["彩雲の間", "さいうんのあいだ"],
	["千里の江陵", "せんりのこうりょう"],
	["一日にして還る", "いちじつにしてかえる"],
	["両岸の猿声", "りょうがんのえんせい"],
	["啼いて住まざるに", "ないてやまざるに"],
	["軽舟", "けいしゅう"],
	["己に過ぐ", "すでにすぐ"],
	["万重の山", "ばんちょうのやま"],
	["烏啼いて", "からすないて"],
	["霜天に満つ", "しも、てんにみつ"],
	["江楓", "こうふう"],
	["漁火", "ぎょか"],
	["愁眠に対す", "しゅうみんにたいす"],
	["姑蘇城外", "こそじょうがい"],
	["寒山寺", "かんざんじ"],
	["夜半の鐘声", "やはんのしょうせい"],
	["客船に到る", "かくせんにいたる"],
	["空山", "くうざん"],
	["但だ", "ただ"],
	["人語の響き", "じんごのひびき"],
	["返景", "へんけい"],
	["深林に入り", "しんりんにいり"],
	["深林", "しんりん"],
	["復た", "また"],
	["青苔の上", "せいたいのうえ"],
	["渭城の朝雨", "いじょうのちょうう"],
	["軽塵を潤す", "けいじんをうるおす"],
	["客舎青青", "かくしゃせいせい"],
	["柳色新たなり", "りゅうしょくあらたなり"],
	["西のかた", "にしのかた"],
	["陽関を出づれば", "ようかんをいづれば"],
	["故人無からん", "こじんなからん"],
	["故人を思う", "こじんをおもう"],
	["千山", "せんざん"],
	["万径", "ばんけい"],
	["人蹤滅す", "じんしょうめっす"],
	["孤舟", "こしゅう"],
	["蓑笠の翁", "さりゅうのおきな"],
	["寒江", "かんこう"],
	["白日", "はくじつ"],
	["山に依りて尽き", "やまによりてつき"],
	["海に入りて流る", "うみにいりてながる"],
	["千里の目を窮めんと欲し", "せんりのめをきわめんとほっし"],
	["更に上る", "さらにのぼる"],
	["一層の楼", "いっそうのろう"],
	["鶯啼いて", "うぐいすないて"],
	["緑 紅に映ず", "みどり、くれないにえいず"],
	["紅に映ず", "くれないにえいず"],
	["水村", "すいそん"],
	["山郭", "さんかく"],
	["酒旗の風", "しゅきのかぜ"],
	["南朝", "なんちょう"],
	["四百八十寺", "しひゃくはっしんじ"],
	["多少の楼台", "たしょうのろうだい"],
	["煙雨", "えんう"],
	["遠く寒山に上れば", "とおくかんざんにのぼれば"],
	["石径斜めなり", "せっけいななめなり"],
	["生ずる処", "しょうずるところ"],
	["人家有り", "じんかあり"],
	["車を停めて", "くるまをとどめて"],
	["坐ろに愛す", "そぞろにあいす"],
	["楓林の晩", "ふうりんのくれ"],
	["楓林", "ふうりん"],
	["霜葉は", "そうようは"],
	["二月の花よりも紅なり", "にがつのはなよりもくれないなり"],
	["両人", "りょうじん"],
	["対酌すれば", "たいしゃくすれば"],
	["山花開く", "さんかひらく"],
	["我酔うて", "われようて"],
	["眠らんと欲す", "ねむらんとほっす"],
	["卿且く去れ", "けい、しばらくされ"],
	["明朝", "みょうちょう"],
	["意有らば", "いあらば"],
	["琴を抱いて来たれ", "ことをだいてきたれ"],
	["花間", "かかん"],
	["一壺の酒", "いっこのさけ"],
	["独り酌みて", "ひとりくみて"],
	["相親しむ無し", "あいしたしむなし"],
	["杯を挙げて", "さかずきをあげて"],
	["明月を邀え", "めいげつをむかえ"],
	["影に対して", "かげにたいして"],
	["三人と成る", "さんにんとなる"],
	["独り坐す", "ひとりざす"],
	["幽篁の裏", "ゆうこうのうち"],
	["琴を弾じて", "ことをだんじて"],
	["長嘯す", "ちょうしょうす"],
	["来たりて相照らす", "きたりてあいてらす"],
	["老い易く", "おいやすく"],
	["学成り難し", "がくなりがたし"],
	["一寸の光陰", "いっすんのこういん"],
	["軽んずべからず", "かろんずべからず"],
	["未だ覚めず", "いまださめず"],
	["池塘", "ちとう"],
	["階前の梧桐", "かいぜんのごとう"],
	["已に秋声", "すでにしゅうせい"],
	["廬を結んで", "いおりをむすんで"],
	["人境に在り", "じんきょうにあり"],
	["而も", "しかも"],
	["車馬の喧しき無し", "しゃばのかまびすしきなし"],
	["何ぞ能く爾るやと", "なんぞよくしかるやと"],
	["地自ずから偏なり", "ち、おのずからへんなり"],
	["春宵", "しゅんしょう"],
	["値千金", "あたいせんきん"],
	["花に清香有り", "はなにせいこうあり"],
	["月に陰有り", "つきにかげあり"],
	["歌管", "かかん"],
	["楼台", "ろうだい"],
	["声細細", "こえさいさい"],
	["鞦韆", "しゅうせん"],
	["院落", "いんらく"],
	["夜沈沈", "よるちんちん"],
	["少小", "しょうしょう"],
	["老大にして回る", "ろうだいにしてかえる"],
	["郷音", "きょうおん"],
	["改まる無きも", "あらたまるなきも"],
	["鬢毛衰う", "びんもうおとろう"],
	["相見て", "あいみて"],
	["相識らず", "あいしらず"],
	["笑いて問う", "わらいてとう"],
	["客は何れの処より来たると", "かくはいずれのところよりきたると"],
	["何れの処よりか", "いずれのところよりか"],
	["秋風至る", "しゅうふういたる"],
	["蕭蕭として", "しょうしょうとして"],
	["雁群を送る", "がんぐんをおくる"],
	["朝来", "ちょうらい"],
	["庭樹に入り", "ていじゅにいり"],
	["孤客", "こかく"],
	["最も先ず聞く", "もっともまずきく"],
	# Frequent / creative Kanshi compounds verified to misread
	["水に映じて清し", "みずにえいじてきよし"],
	["酔夢に伴い", "すいむにともない"],
	["雲深きに入る", "くもふかきにいる"],
	["孤影を照らし", "こえいをてらし"],
	["独り坐して", "ひとりざして"],
	["幽懐を寄す", "ゆうかいをよす"],
	["古寺の鐘", "こじのかね"],
	["酔い来たりて", "よいきたりて"],
	["琴を抱き眠る", "ことをだきねむる"],
	["琴の声", "ことのこえ"],
	["白雲を看る", "はくうんをみる"],
	["遠天を望む", "えんてんをのぞむ"],
	["袂に入りて涼し", "たもとにいりてすずし"],
	["塵世を忘る", "じんせいをわする"],
	["仙鶴", "せんかく"],
	["清露", "せいろ"],
	["対酒", "たいしゅ"],
	["氷月", "ひょうげつ"],
	["竹夜", "ちくや"],
	["鳴蝉", "めいせん"],
	["寒宵", "かんしょう"],
	["征雁", "せいがん"],
	["孤鶴", "こかく"],
	["酔月", "すいげつ"],
	["清宵", "せいしょう"],
	["独酌", "どくしゃく"],
	["雪暁", "せつぎょう"],
	["野鶴", "やかく"],
	["青松", "せいしょう"],
	["玉笛", "ぎょくてき"],
	["白鷺", "しらさぎ"],
	["雪虎", "せっこ"],
	["紅梅", "こうばい"],
	["霜朝", "そうちょう"],
	["水鴨", "みずがも"],
	["紅葉", "こうよう"],
	["野鹿", "のじか"],
	["黄鶯", "こうおう"],
	["白鶴", "はっかく"],
	["帰燕", "きえん"],
	["寒雀", "かんじゃく"],
	["古琴", "こきん"],
	["残月", "ざんげつ"],
	["歳晩", "さいばん"],
	["西風", "せいふう"],
	["東風", "とうふう"],
	["涼風", "りょうふう"],
	["微風", "びふう"],
	["清風", "せいふう"],
	["和風", "わふう"],
	["寒風", "かんぷう"],
	["流蛍", "りゅうけい"],
	["晩風", "ばんぷう"],
	["寒鴉", "かんあ"],
	["飛鳥", "ひちょう"],
	["山鳥", "さんちょう"],
	["水鳥", "みずどり"],
	["鐘声", "しょうせい"],
	["老松", "ろうしょう"],
	["閑居", "かんきょ"],
	["涼夜", "りょうや"],
	["江夜", "こうや"],
	["冬夜", "とうや"],
	["忘憂", "ぼうゆう"],
	["星河", "せいが"],
	["花下", "かか"],
	["花径", "かけい"],
	["荷池", "かち"],
	["濁酒", "だくしゅ"],
	["淡月", "たんげつ"],
	["江村", "こうそん"],
	["江楼", "こうろう"],
	["竹院", "ちくいん"],
	["柳岸", "りゅうがん"],
	["草庵", "そうあん"],
	["松陰", "しょういん"],
	["渓畔", "けいはん"],
	["江上", "こうじょう"],
	["古道", "こどう"],
	["翠竹", "すいちく"],
	["松軒", "しょうけん"],
	["茅屋", "ぼうおく"],
	["草堂", "そうどう"],
	["山中", "さんちゅう"],
	["雪山", "せつざん"],
	["梅園", "ばいえん"],
	["炉火", "ろか"],
	["夏夜", "かや"],
	["白露", "はくろ"],
	["白雪", "はくせつ"],
	["落花", "らっか"],
	["霜風", "そうふう"],
	["春水", "しゅんすい"],
	["暖風", "だんぷう"],
	["山月", "さんげつ"],
	["入りて", "いりて"],
	["看る", "みる"],
	["是れ", "これ"],
	["已に", "すでに"],
]

# Phrase / word replacements for Waka & Haiku (和歌・俳句)
const _WAKA_HAIKU_RAW := [
	# Classic Waka verified mispronunciations & classical mora-exact readings
	["わが身世にふる", "わがみよにふる"],
	["うち出でてみれば", "うちいでてみれば"],
	["白妙の", "しろたえの"],
	["富士の高嶺に", "ふじのたかねに"],
	["かりほの庵の", "かりほのいおの"],
	["苫をあらみ", "とまをあらみ"],
	["わが衣手は", "わがころもでは"],
	["神代も聞かず", "かみよもきかず"],
	["竜田川", "たつたがわ"],
	["行くも帰るも", "ゆくもかえるも"],
	["逢坂の関", "おうさかのせき"],
	["逢坂の", "おうさかの"],
	["春の日に", "はるのひに"],
	["見しやそれとも", "みしやそれとも"],
	["わかぬ間に", "わかぬまに"],
	["夜半の月かな", "よわのつきかな"],
	["短き夜半を", "みじかきよわを"],
	["花の下にて", "はなのしたにて"],
	["その如月の", "そのきさらぎの"],
	["望月のころ", "もちづきのころ"],
	["花も紅葉も", "はなももみじも"],
	["浦の苫屋の", "うらのとまやの"],
	["秋の夕暮れ", "あきのゆうぐれ"],
	["秋の夕", "あきのゆう"],
	["東風吹かば", "こちふかば"],
	["主なしとて", "あるじなしとて"],
	["山鳥の尾の", "やまどりのおの"],
	["ながながし夜を", "ながながしよを"],
	["ひとりかも寝む", "ひとりかもねむ"],
	["照れる春日に", "てれるはるひに"],
	["心悲しも", "うらがなしも"],
	["独りし思へば", "ひとりしおもえば"],
	["小島の磯の", "こじまのいその"],
	["白砂に", "しらすなに"],
	["ふれも見で", "ふれもみで"],
	["夜をこめて", "よをこめて"],
	["鳥のそら音は", "とりのそらねは"],
	["紅葉踏み分け", "もみじふみわけ"],
	["鴫立つ沢の", "しぎたつさわの"],
	["春の夜の", "はるのよの"],
	["夢の浮橋", "ゆめのうきはし"],
	["峰に別るる", "みねにわかるる"],
	["横雲の空", "よこぐものそら"],
	["香ににほひける", "かににおいける"],
	# Creative & classical Waka verified mispronunciations
	["夏の夜に", "なつのよに"],
	["冬の夜に", "ふゆのよに"],
	["長き夜を", "ながきよを"],
	["深まる夜を", "ふかまるよるを"],
	["冴えわたる夜の", "さえわたるよの"],
	["澄みわたる夜の", "すみわたるよの"],
	["遠き鐘の音", "とおきかねのね"],
	["鐘の音響く", "かねのねひびく"],
	["鐘の音", "かねのおと"],
	["遠き故郷", "とおきふるさと"],
	["胸に抱かむ", "むねにいだかむ"],
	["春ぞ愛しき", "はるぞいとしき"],
	["梅が香の", "うめがかの"],
	["ただ聴き入る", "ただききいる"],
	["ひとり居て", "ひとりいて"],
	["温めつつ居り", "あたためつつおり"],
	["池の水面の", "いけのみなもの"],
	["霜降れる", "しもふれる"],
	["軒端に", "のきばに"],
	["軒端の", "のきばの"],
	["寒月の", "かんげつの"],
	["萩の花", "はぎのはな"],
	["千年の詩を", "ちとせのうたを"],
	["詩を口ずさむ", "うたをくちずさむ"],
	["古き詩", "ふるきうた"],
	["詩の声", "うたのこえ"],
	["古き世の", "ふるきよの"],
	["憂き世のことを", "うきよのことを"],
	["とくる山辺の", "とくるやまべの"],
	["朝の野辺の", "あさののべの"],
	["きらめく野辺の", "きらめくのべの"],
	["野辺みれば", "のべみれば"],
	["この宵は", "このよいは"],
	["風流の", "ふうりゅうの"],
	["夜もすがら", "よもすがら"],
	["凍れる星を", "こおれるほしを"],
	["墨染めの", "すみぞめの"],
	["蛍火の", "ほたるびの"],
	["木のもとに", "このもとに"],
	["涼風の", "すずかぜの"],
	["涼風や", "すずかぜや"],
	["青葉山", "あおばやま"],
	["古道照らす", "ふるみちてらす"],
	# Classic & creative Haiku verified mispronunciations
	["古池や", "ふるいけや"],
	["蛙飛びこむ", "かわずとびこむ"],
	["蛙鳴く", "かわずなく"],
	["閑さや", "しずかさや"],
	["岩にしみ入る", "いわにしみいる"],
	["分け入っても", "わけいっても"],
	["五月雨を", "さみだれを"],
	["五月雨の", "さみだれの"],
	["五月雨や", "さみだれや"],
	["最上川", "もがみがわ"],
	["大河を前に", "たいがをまえに"],
	["家二軒", "いえにけん"],
	["夏草や", "なつくさや"],
	["兵どもが", "つわものどもが"],
	["かけ廻る", "かけめぐる"],
	["痩蛙", "やせがえる"],
	["まけるな一茶", "まけるないっさ"],
	["これに有り", "これにあり"],
	["日の当りたる", "ひのあたりたる"],
	["日当りながら", "ひあたりながら"],
	["桐一葉", "きりひとは"],
	["天河", "あまのがわ"],
	["深く息吐く", "ふかくいきはく"],
	["遠き雷", "とおきかみなり"],
	["松の枝折る", "まつのえだおる"],
	["夜の更け", "よるのふけ"],
	["夜長かな", "よながかな"],
	["夕立や", "ゆうだちや"],
	["夕立の", "ゆうだちの"],
	["美酒の香", "びしゅのか"],
	["墨の香や", "すみのかや"],
	["墨の香", "すみのか"],
	["寒椿", "かんつばき"],
	["氷柱垂れ", "つららたれ"],
	["草の庵", "くさのいおり"],
	["初雁や", "はつかりや"],
	["初雁の", "はつかりの"],
	["灯りかな", "あかりかな"],
	["静寂かな", "しじまかな"],
	["燕来る", "つばめくる"],
	["古池の面に", "ふるいけのもに"],
	["白露の", "しらつゆの"],
	["白露や", "しらつゆや"],
	["白露に", "しらつゆに"],
	["紅葉散る", "もみじちる"],
	["紅葉", "もみじ"],
	["東風", "こち"],
	["涼風", "すずかぜ"],
	["夜半", "よわ"],
	["漁火", "いさりび"],
	["佐保姫", "さほひめ"],
	["陽炎", "かげろう"],
	["蝉時雨", "せみしぐれ"],
	["松が枝", "まつがえ"],
	["柴の戸", "しばのと"],
	["旅衣", "たびごろも"],
	["山路", "やまじ"],
	["川面", "かわも"],
	["水面", "みなも"],
	["野辺", "のべ"],
	["山辺", "やまべ"],
	["一人", "ひとり"],
	["出でて", "いでて"],
	["入りて", "いりて"],
]

# Phrase / word replacements for Senryu (川柳)
const _SENRYU_RAW := [
	["捕えてみれば", "とらえてみれば"],
	["なって出て行く", "なってでてゆく"],
	["真似て腹掛け", "まねてはらがけ"],
	["医者殿も", "いしゃどのも"],
	["亭主殿", "ていしゅどの"],
	["肴がうまし", "さかながうまし"],
	["涼をとるなり", "りょうをとるなり"],
	["鐘を聞く夜", "かねをきくよる"],
	["いい日和かな", "いいひよりかな"],
	["春が来にけり", "はるがきにけり"],
	["来にけり", "きにけり"],
	["明日またやろ", "あしたまたやろ"],
	["また明日かな", "またあしたかな"],
	["夕立に", "ゆうだちに"],
	["腹掛け", "はらがけ"],
	["肴", "さかな"],
	["日和", "ひより"],
]

# Common mispronunciations shared across all Japanese poem types and meanings
const _COMMON_RAW := [
	# Compound verbs with 入る (いる vs はいる) — frequent Japanese TTS misreadings
	["しみ入る", "しみいる"],
	["染み入る", "しみいる"],
	["しみ入り", "しみいり"],
	["染み入り", "しみいり"],
	["分け入る", "わけいる"],
	["分け入り", "わけいり"],
	["分け入っ", "わけいっ"],
	["聴き入る", "ききいる"],
	["聞き入る", "ききいる"],
	["聴き入り", "ききいり"],
	["聞き入り", "ききいり"],
	["吹き入る", "ふきいる"],
	["踏み入る", "ふみいる"],
	["忍び入る", "しのびいる"],
	["酔虎", "すいこ"],
	["五月雨", "さみだれ"],
	["最上川", "もがみがわ"],
	["兵ども", "つわものども"],
	["徳利", "とっくり"],
	["囲炉裏", "いろり"],
	["葛根湯", "かっこんとう"],
	["お猪口", "おちょこ"],
	["団扇", "うちわ"],
	["西瓜", "すいか"],
	["初鰹", "はつがつお"],
	["居候", "いそうろう"],
	["大晦日", "おおみそか"],
	["千鳥足", "ちどりあし"],
	["ご隠居", "ごいんきょ"],
	["蚊帳", "かや"],
	["軒端", "のきば"],
	["白妙", "しろたえ"],
	["如月", "きさらぎ"],
	["望月", "もちづき"],
	["横雲", "よこぐも"],
	["寒椿", "かんつばき"],
	["氷柱", "つらら"],
	["初雁", "はつかり"],
	["彼方", "かなた"],
	["一艘", "いっそう"],
	["草葺き", "くさぶき"],
	["高殿", "たかどの"],
	["漁火", "いさりび"],
	["灯火", "ともしび"],
	["黄鶯", "こうおう"],
	["幽篁", "ゆうこう"],
	["長嘯", "ちょうしょう"],
	["鞦韆", "しゅうせん"],
	["梧桐", "ごとう"],
	["池塘", "ちとう"],
	["鬢毛", "びんもう"],
	["蕭蕭", "しょうしょう"],
	["牀前", "しょうぜん"],
	["姑蘇", "こそ"],
	["寒山寺", "かんざんじ"],
	["渭城", "いじょう"],
	["蓑笠", "さりゅう"],
	["人蹤", "じんしょう"],
	["茅屋", "ぼうおく"],
	["楓林", "ふうりん"],
	["江村", "こうそん"],
	["松軒", "しょうけん"],
	["荷池", "かち"],
	["濁酒", "だくしゅ"],
	["雪虎", "せっこ"],
	["白鶴", "はっかく"],
	["寒雀", "かんじゃく"],
	["寒鴉", "かんあ"],
	["一壺", "いっこ"],
	["玉笛", "ぎょくてき"],
	["酔月", "すいげつ"],
	["清宵", "せいしょう"],
	["雪暁", "せつぎょう"],
	["野鶴", "やかく"],
	["白鷺", "しらさぎ"],
	["水鴨", "みずがも"],
	["野鹿", "のじか"],
	["残月", "ざんげつ"],
	["晩風", "ばんぷう"],
	["忘憂", "ぼうゆう"],
	["柳岸", "りゅうがん"],
	["山郭", "さんかく"],
	["鳴蝉", "めいせん"],
	["征雁", "せいがん"],
	["孤鶴", "こかく"],
	["仙鶴", "せんかく"],
	["幽懐", "ゆうかい"],
	["袂", "たもと"],
	["鴫", "しぎ"],
	["苫", "とま"],
	["萩", "はぎ"],
]

# Historical kana (歴史的仮名遣い) -> modern phonetic hiragana for TTS clarity
const _HISTORICAL_KANA_RAW := [
	["からくれなゐ", "からくれない"],
	["やは肌", "やわはだ"],
	["たはむる", "たわむる"],
	["あはれ", "あわれ"],
	["うぐひす", "うぐいす"],
	["にほひおこせよ", "においおこせよ"],
	["にほひける", "においける"],
	["にほふ", "におう"],
	["匂ふ", "におう"],
	["よこたふ", "よこたう"],
	["味ははむ", "あじわわむ"],
	["思ひ出づらむ", "おもいいづらむ"],
	["思へば", "おもえば"],
	["思ふ", "おもう"],
	["逢ひて", "あいて"],
	["舞ひ落つ", "まいおつ"],
	["酔ひしれて", "よいしれて"],
	["尽きぬ想ひ", "つきぬおもい"],
	["想ひ", "おもい"],
	["くへば", "くえば"],
	["言へば", "いえば"],
	["袖のうへ", "そでのうえ"],
	["かへる", "かえる"],
	["移ろふ", "うつろう"],
	["酔はむ", "よわむ"],
	["願はくは", "ねがわくは"],
	["いたづらに", "いたずらに"],
	["しづ心", "しずごころ"],
]

static var _sorted_kanshi: Array = []
static var _sorted_waka_haiku: Array = []
static var _sorted_senryu: Array = []
static var _sorted_common: Array = []
static var _sorted_kana: Array = []
static var _initialized: bool = false


static func _ensure_sorted() -> void:
	if _initialized:
		return
	_sorted_kanshi = _sort_by_length_desc(_KANSHI_RAW)
	_sorted_waka_haiku = _sort_by_length_desc(_WAKA_HAIKU_RAW)
	_sorted_senryu = _sort_by_length_desc(_SENRYU_RAW)
	_sorted_common = _sort_by_length_desc(_COMMON_RAW)
	_sorted_kana = _sort_by_length_desc(_HISTORICAL_KANA_RAW)
	_initialized = true


static func _sort_by_length_desc(rules: Array) -> Array:
	var copy: Array = rules.duplicate()
	copy.sort_custom(func(a: Array, b: Array) -> bool:
		return str(a[0]).length() > str(b[0]).length()
	)
	return copy


static func _apply_rules(text: String, rules: Array) -> String:
	var out := text
	for pair in rules:
		var src: String = pair[0]
		if out.find(src) != -1:
			out = out.replace(src, pair[1])
	return out


## Normalize Japanese text for TTS reading by converting mispronunciation-prone
## kanji, classical phrases, and historical kana into hiragana.
static func normalize_for_tts(text: String, poem_type: String = "", phase: String = "poem") -> String:
	if text.is_empty():
		return text
	_ensure_sorted()
	var out := text

	if phase == "poem":
		if poem_type == "kanshi":
			out = _apply_rules(out, _sorted_kanshi)
		elif poem_type == "waka" or poem_type == "haiku":
			out = _apply_rules(out, _sorted_waka_haiku)
		elif poem_type == "senryu":
			out = _apply_rules(out, _sorted_senryu)

	out = _apply_rules(out, _sorted_common)
	out = _apply_rules(out, _sorted_kana)
	return out


static func _split_phrases_on_whitespace(line: String) -> PackedStringArray:
	var normalized := line.replace("　", " ").replace("、", " ").strip_edges()
	var parts := normalized.split(" ", false)
	var out := PackedStringArray()
	for p in parts:
		var s := p.strip_edges()
		if not s.is_empty():
			out.append(s)
	return out


static func _collapse_spaces_to_comma(line: String) -> String:
	var normalized := line.replace("　", " ").strip_edges()
	var parts := normalized.split(" ", false)
	var clean := PackedStringArray()
	for p in parts:
		var s := p.strip_edges()
		if not s.is_empty():
			clean.append(s)
	return "、".join(clean)


## Build phrase-segmented recital chunks with genre-appropriate pauses:
## - Kanshi: per verse line (五言・七言などの各句ごと), with a longer couplet pause after line 2
## - Waka: 5-7-5-7-7 phrases, with a longer breath pause between 上の句 (5-7-5) and 下の句 (7-7)
## - Haiku / Senryu: 5-7-5 phrases (or free-verse phrases) with even poetic pauses
## Each item is {"text": String, "raw_text": String, "pause_after": float}.
static func build_recital_segments(raw_text: String, poem_type: String, lang_code: String, phase: String = "poem") -> Array:
	var segments: Array = []
	var trimmed := raw_text.strip_edges()
	if trimmed.is_empty():
		return segments

	if phase != "poem":
		var norm := normalize_for_tts(trimmed, poem_type, phase) if lang_code == "ja-JP" else trimmed
		segments.append({
			"text": norm,
			"raw_text": trimmed,
			"pause_after": 0.0,
		})
		return segments

	if poem_type == "kanshi":
		var raw_lines := trimmed.split("\n", false)
		var lines := PackedStringArray()
		for l in raw_lines:
			var s := l.strip_edges()
			if not s.is_empty():
				lines.append(s)
		var total := lines.size()
		for i in range(total):
			var line_raw: String = lines[i]
			var speak_line := line_raw
			if lang_code == "ja-JP":
				# Normalize before converting internal spaces to commas so multi-word rules match.
				speak_line = normalize_for_tts(line_raw, "kanshi", "poem")
				speak_line = _collapse_spaces_to_comma(speak_line)
			var pause := 0.0
			if i < total - 1:
				if total >= 4 and i == 1:
					pause = 0.85 if lang_code == "ja-JP" else 0.80
				else:
					pause = 0.62 if lang_code == "ja-JP" else 0.58
			segments.append({
				"text": speak_line,
				"raw_text": line_raw,
				"pause_after": pause,
			})
		return segments

	if poem_type == "waka":
		var raw_lines := trimmed.split("\n", false)
		var entries: Array = [] # [{"raw": String, "is_kami_end": bool}]
		var line_count := raw_lines.size()
		for li in range(line_count):
			var line_phrases := _split_phrases_on_whitespace(raw_lines[li])
			for pi in range(line_phrases.size()):
				var is_kami_end := (line_count >= 2 and li == 0 and pi == line_phrases.size() - 1)
				entries.append({
					"raw": line_phrases[pi],
					"is_kami_end": is_kami_end,
				})
		var total := entries.size()
		for i in range(total):
			var entry: Dictionary = entries[i]
			var raw_p: String = str(entry["raw"])
			var speak_p := normalize_for_tts(raw_p, "waka", "poem") if lang_code == "ja-JP" else raw_p
			var pause := 0.0
			if i < total - 1:
				var kami_break := bool(entry["is_kami_end"]) or (total == 5 and i == 2)
				pause = 0.72 if kami_break else 0.46
			segments.append({
				"text": speak_p,
				"raw_text": raw_p,
				"pause_after": pause,
			})
		return segments

	# Haiku & Senryu (5-7-5 phrases, or free-verse space-separated phrases)
	var phrases := _split_phrases_on_whitespace(trimmed.replace("\n", " "))
	var p_total := phrases.size()
	for i in range(p_total):
		var raw_p: String = phrases[i]
		var speak_p := normalize_for_tts(raw_p, poem_type, "poem") if lang_code == "ja-JP" else raw_p
		var pause := 0.52 if i < p_total - 1 else 0.0
		segments.append({
			"text": speak_p,
			"raw_text": raw_p,
			"pause_after": pause,
		})
	return segments


## Format segmented poem text with genre-specific pacing instructions for
## single-request generative TTS engines (e.g. Gemini TTS).
static func format_for_gemini_tts(segments: Array, poem_type: String, lang_code: String, phase: String = "poem") -> String:
	if segments.is_empty():
		return ""
	if phase != "poem":
		return "ゆったりと落ち着いた声で現代語訳を朗読してください：\n" + str(segments[0].get("text", ""))

	var lines := PackedStringArray()
	for i in range(segments.size()):
		var seg: Dictionary = segments[i]
		var txt: String = str(seg.get("text", ""))
		var pause: float = float(seg.get("pause_after", 0.0))
		if i < segments.size() - 1:
			if lang_code == "zh-CN":
				lines.append(txt + ("。" if pause >= 0.75 else "，"))
			elif poem_type == "waka" and pause >= 0.65:
				lines.append(txt + "。")
			else:
				lines.append(txt + "、")
		else:
			lines.append(txt + ("。" if lang_code == "zh-CN" else ""))

	var joined := "\n".join(lines)
	if poem_type == "kanshi":
		if lang_code == "zh-CN":
			return "请以古诗朗诵的节奏，按五言或七言逐句停顿、沉稳而富有韵味地朗诵：\n" + joined
		return "漢詩の書き下し文です。五言・七言の各句ごとに一呼吸おいて、格調高くゆったりと朗読してください：\n" + joined
	if poem_type == "waka":
		return "和歌です。五・七・五・七・七の各句の間で間（ま）をとり、上の句と下の句の間はやや長めに一呼吸おいて、ゆったりと情緒豊かに朗読してください：\n" + joined
	if poem_type == "haiku" or poem_type == "senryu":
		return "五・七・五の各句の間で一呼吸おいて、ゆったりと情緒豊かに朗読してください：\n" + joined
	return "ゆったりと情緒豊かに詩を朗読してください：\n" + joined
