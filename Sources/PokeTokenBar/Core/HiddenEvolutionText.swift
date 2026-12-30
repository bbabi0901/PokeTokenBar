import Foundation

/// Strings of the hidden evolution conditions (#68): the six hints, the revealed condition parts, and the evolution section.
/// Portuguese and Russian type names fall back to English (PokéAPI has none); move names are shown as their PokéAPI identifier.
extension L {
    var hintFriendship: String { t("친해져야 한다", "It needs a close bond", "なかよくならないと進化しない", "Necesita un fuerte vínculo", "Il faut un lien fort", "Precisa de um vínculo forte", "Dafür braucht es ein enges Band", "Нужна крепкая дружба") }
    var hintTimeOfDay: String { t("시간대가 맞아야 한다", "The time of day must be right", "時間帯が合う必要がある", "La hora del día debe ser la adecuada", "Il faut la bonne heure de la journée", "O horário do dia precisa ser o certo", "Die Tageszeit muss passen", "Нужно подходящее время суток") }
    var hintMove: String { t("특정 기술이 필요하다", "It needs a certain move", "特定の技が必要", "Necesita un movimiento concreto", "Il faut une certaine capacité", "Precisa de um golpe específico", "Dafür braucht es eine bestimmte Attacke", "Нужен определённый приём") }
    var hintParty: String { t("파티 구성이 맞아야 한다", "The party must be right", "パーティの編成が合う必要がある", "El equipo debe ser el adecuado", "Il faut la bonne composition d’équipe", "A equipe precisa ser a certa", "Das Team muss passen", "Нужен подходящий состав команды") }
    var hintGenderStats: String { t("성별이나 능력치가 맞아야 한다", "Its gender or stats must be right", "性別や能力が合う必要がある", "El sexo o las estadísticas deben ser los adecuados", "Il faut le bon sexe ou les bonnes stats", "O sexo ou os atributos precisam ser os certos", "Geschlecht oder Werte müssen passen", "Нужны подходящие пол или характеристики") }
    var hintSpecial: String { t("특별한 조건이 있다", "There is a special condition", "特別な条件がある", "Hay una condición especial", "Il y a une condition particulière", "Há uma condição especial", "Es gibt eine besondere Bedingung", "Есть особое условие") }

    func condFriendship(_ n: Int) -> String { t("친밀도 \(n) 이상", "Friendship \(n)+", "なかよし度 \(n) 以上", "Amistad \(n)+", "Amitié \(n)+", "Amizade \(n)+", "Freundschaft \(n)+", "Дружба \(n)+") }
    func condMove(_ move: String, level: Int) -> String {
        t("\(move) 습득(Lv.\(level))", "Learns \(move) (Lv.\(level))", "\(move) を覚える(Lv.\(level))", "Aprende \(move) (Nv. \(level))", "Apprend \(move) (N. \(level))", "Aprende \(move) (Nv. \(level))", "Lernt \(move) (Lv. \(level))", "Выучивает \(move) (ур. \(level))")
    }
    var condDay: String { t("낮(06~18시)", "Daytime (06-18h)", "昼(6〜18時)", "De día (6-18 h)", "Le jour (6-18 h)", "De dia (6-18 h)", "Tagsüber (6-18 Uhr)", "Днём (6-18 ч)") }
    var condNight: String { t("밤(18~06시)", "Night (18-06h)", "夜(18〜6時)", "De noche (18-6 h)", "La nuit (18-6 h)", "De noite (18-6 h)", "Nachts (18-6 Uhr)", "Ночью (18-6 ч)") }
    var condDayBeforeDusk: String { t("낮(06~17시)", "Daytime (06-17h)", "昼(6〜17時)", "De día (6-17 h)", "Le jour (6-17 h)", "De dia (6-17 h)", "Tagsüber (6-17 Uhr)", "Днём (6-17 ч)") }
    var condDusk: String { t("황혼(17~18시)", "Dusk (17-18h)", "夕方(17〜18時)", "Al atardecer (17-18 h)", "Au crépuscule (17-18 h)", "Ao entardecer (17-18 h)", "Abenddämmerung (17-18 Uhr)", "В сумерках (17-18 ч)") }
    func condPartySpecies(_ name: String) -> String { t("파티에 \(name)", "\(name) in the party", "パーティに\(name)", "\(name) en el equipo", "\(name) dans l’équipe", "\(name) na equipe", "\(name) im Team", "\(name) в команде") }
    func condPartyType(_ type: String) -> String { t("파티에 \(type) 타입", "A \(type) type in the party", "パーティに\(type)タイプ", "Tipo \(type) en el equipo", "Type \(type) dans l’équipe", "Tipo \(type) na equipe", "\(type)-Typ im Team", "Тип «\(type)» в команде") }
    var condFemale: String { t("암컷", "Female", "メス", "Hembra", "Femelle", "Fêmea", "Weiblich", "Самка") }
    var condMale: String { t("수컷", "Male", "オス", "Macho", "Mâle", "Macho", "Männlich", "Самец") }
    func condStats(_ stats: StatsComparison) -> String {
        switch stats {
        case .attackGreater: return t("공격 > 방어", "Attack > Defense", "こうげき > ぼうぎょ", "Ataque > Defensa", "Attaque > Défense", "Ataque > Defesa", "Angriff > Verteidigung", "Атака > Защита")
        case .defenseGreater: return t("공격 < 방어", "Attack < Defense", "こうげき < ぼうぎょ", "Ataque < Defensa", "Attaque < Défense", "Ataque < Defesa", "Angriff < Verteidigung", "Атака < Защита")
        case .equal: return t("공격 = 방어", "Attack = Defense", "こうげき = ぼうぎょ", "Ataque = Defensa", "Attaque = Défense", "Ataque = Defesa", "Angriff = Verteidigung", "Атака = Защита")
        }
    }
    var condShed: String { t("빈 칸이 있으면 껍질몬도 생긴다", "A free slot also gets a Shedinja", "空きがあればヌケニンも生まれる", "Con un hueco libre también nace un Shedinja", "Une place libre accueille aussi un Munja", "Com uma vaga livre também nasce um Shedinja", "Ein freier Platz bekommt zusätzlich ein Shedinja", "Свободное место получит ещё и Шединджа") }
    func condReleased(_ n: Int) -> String { t("같은 종 \(n)마리 내보내기", "Release \(n) of the same species", "同じ種類を\(n)匹逃がす", "Liberar \(n) de la misma especie", "Relâcher \(n) de la même espèce", "Soltar \(n) da mesma espécie", "\(n) der gleichen Art freilassen", "Отпустить \(n) той же породы") }
    func condUsageSegments(_ n: Int) -> String { t("대표로 토큰을 쓴 5시간 구간 \(n)개", "\(n) five-hour segments with tokens used as the representative", "代表でトークンを使った5時間区間が\(n)個", "\(n) tramos de 5 horas con tokens como representante", "\(n) tranches de 5 h avec des tokens comme représentant", "\(n) intervalos de 5 horas com tokens como representante", "\(n) Fünf-Stunden-Abschnitte mit Tokens als Repräsentant", "\(n) пятичасовых отрезков с токенами в роли главного") }
    func condHeavySegments(_ n: Int) -> String { t("대표로 5시간 한도의 절반 이상을 쓴 구간 \(n)개", "\(n) five-hour segments with half the limit used as the representative", "代表で5時間の上限の半分以上を使った区間が\(n)個", "\(n) tramos de 5 horas con la mitad del límite usada como representante", "\(n) tranches de 5 h avec la moitié de la limite utilisée comme représentant", "\(n) intervalos de 5 horas com metade do limite usada como representante", "\(n) Fünf-Stunden-Abschnitte mit mindestens halbem Limit als Repräsentant", "\(n) пятичасовых отрезков с половиной лимита в роли главного") }
    func condFullSegments(_ n: Int) -> String { t("대표로 5시간 한도 100%에 닿은 구간 \(n)개", "\(n) five-hour segments that hit 100% of the limit as the representative", "代表で5時間の上限の100%に達した区間が\(n)個", "\(n) tramos de 5 horas que llegaron al 100 % del límite como representante", "\(n) tranches de 5 h ayant atteint 100 % de la limite comme représentant", "\(n) intervalos de 5 horas que atingiram 100% do limite como representante", "\(n) Fünf-Stunden-Abschnitte mit 100 % des Limits als Repräsentant", "\(n) пятичасовых отрезков со 100% лимита в роли главного") }
    func condFullWeeks(_ n: Int) -> String { t("대표로 주간 한도 100%에 \(n)번 도달", "Reach 100% of the weekly limit \(n)x as the representative", "代表で週間上限の100%に\(n)回到達", "Llegar \(n)× al 100 % del límite semanal como representante", "Atteindre \(n)× 100 % de la limite hebdomadaire comme représentant", "Atingir \(n)× 100% do limite semanal como representante", "\(n)× 100 % des Wochenlimits als Repräsentant erreichen", "Достичь 100% недельного лимита \(n)× в роли главного") }
    func condPartyReleases(_ n: Int) -> String { t("파티에 있는 동안 다른 포켓몬 \(n)마리 내보내기", "Release \(n) other Pokémon while in the party", "手持ちにいる間に他のポケモンを\(n)匹逃がす", "Liberar \(n) Pokémon más mientras está en el equipo", "Relâcher \(n) autres Pokémon pendant qu’il est dans l’équipe", "Soltar \(n) outros Pokémon enquanto estiver na equipe", "\(n) andere Pokémon freilassen, solange es im Team ist", "Отпустить \(n) других покемонов, пока он в команде") }
    func condLeadTokens(_ n: String) -> String { t("대표로 토큰 \(n) 사용", "\(n) tokens as representative", "代表でトークンを\(n)使う", "\(n) tokens usados como representante", "\(n) tokens utilisés comme représentant", "\(n) tokens usados como representante", "\(n) Tokens als Repräsentant verbraucht", "Потратить \(n) токенов в роли главного") }
    var condPeatBlock: String { t("보름달 밤에 피트블록", "Peat Block on a full-moon night", "満月の夜にピートブロック", "Bloque de Turba en una noche de luna llena", "Bloc de Tourbe une nuit de pleine lune", "Peat Block em uma noite de lua cheia", "Torfblock in einer Vollmondnacht", "Peat Block в полнолуние ночью") }

    /// The species a condition names (Mantyke: Remoraid, Finizen: another Finizen); anything else would read as its number.
    func speciesLabel(_ id: Int) -> String {
        switch id {
        case 223: return t("총어", "Remoraid", "テッポウオ", "Remoraid", "Rémoraid", "Remoraid", "Remoraid", "Remoraid")
        case 963: return t("맨돌핀", "Finizen", "ナミイルカ", "Finizen", "Dofin", "Finizen", "Normifin", "Finizen")
        default: return "#\(id)"
        }
    }

    // MARK: Evolution section of the detail view

    var evolutionTitle: String { t("진화", "Evolution", "進化", "Evolución", "Évolution", "Evolução", "Entwicklung", "Эволюция") }
    var evolutionTrade: String { t("교환", "Trade", "交換", "Intercambio", "Échange", "Troca", "Tausch", "Обмен") }
    var evolutionUnknown: String { "???" }
    var evolutionInBag: String { t("가방에 있음", "in bag", "バッグにあり", "en la mochila", "dans le sac", "na bolsa", "im Beutel", "в сумке") }
    var evolutionEverstone: String { t("변함없는돌을 지녀 진화하지 않는다", "Holding an Everstone, it will not evolve", "かわらずのいしを持っているので進化しない", "Lleva una Piedra Eterna, no evolucionará", "Tient une Pierre Stase, elle n’évoluera pas", "Está com uma Pedra Eterna, não evoluirá", "Trägt einen Ewigstein und entwickelt sich nicht", "Держит Вечный камень и не эволюционирует") }
    var shedinjaAppearedTitle: String { t("껍질몬 출현!", "A Shedinja appeared!", "ヌケニンが現れた！", "¡Ha aparecido un Shedinja!", "Un Munja est apparu !", "Um Shedinja apareceu!", "Ein Shedinja ist erschienen!", "Появился Шединджа!") }
    var shedinjaAppearedBody: String { t("껍질몬이 빈 칸에 들어왔다!", "A Shedinja moved into the free slot!", "ヌケニンが空きに入りました！", "¡Un Shedinja ha ocupado el hueco libre!", "Un Munja a pris la place libre !", "Um Shedinja ocupou a vaga livre!", "Ein Shedinja hat den freien Platz belegt!", "Шединджа занял свободное место!") }
}
