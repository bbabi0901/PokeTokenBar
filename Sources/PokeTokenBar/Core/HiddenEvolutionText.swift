import Foundation

/// Strings of the hidden evolution conditions (#68): the six hints, the revealed condition parts, and the evolution section.
/// Portuguese and Russian type names fall back to English (PokéAPI has none); move names are shown as their PokéAPI identifier.
extension L {
    var hintFriendship: String { t("서로 정이 들어야 할 것 같다…", "It seems to need a close bond…", "なかよくならないと進化しなさそう…", "Parece que necesita un fuerte vínculo…", "Il faut sans doute un lien fort…", "Parece que precisa de um vínculo forte…", "Dafür braucht es wohl ein enges Band…", "Похоже, нужна крепкая дружба…") }
    var hintTimeOfDay: String { t("시간대가 중요한 것 같다…", "The time of day seems to matter…", "時間帯が関係していそう…", "Parece que importa la hora del día…", "L’heure de la journée semble compter…", "O horário do dia parece importar…", "Die Tageszeit scheint wichtig zu sein…", "Похоже, важно время суток…") }
    var hintMove: String { t("어떤 기술이 열쇠인 것 같다…", "A certain move seems to be the key…", "ある技がカギになりそう…", "Parece que un movimiento es la clave…", "Une certaine capacité semble être la clé…", "Parece que um certo golpe é a chave…", "Eine bestimmte Attacke scheint der Schlüssel zu sein…", "Похоже, ключ — определённый приём…") }
    var hintParty: String { t("함께 있는 동료가 중요한 것 같다…", "The company it keeps seems to matter…", "いっしょにいる仲間が関係していそう…", "Parece que importa con quién va…", "Ses compagnons semblent compter…", "Parece que a companhia importa…", "Die Begleiter scheinen wichtig zu sein…", "Похоже, важны спутники в команде…") }
    var hintGenderStats: String { t("성별이나 능력치가 관계있는 것 같다…", "Its gender or stats seem to matter…", "性別や能力が関係していそう…", "Parece que importan el sexo o las estadísticas…", "Le sexe ou les stats semblent compter…", "Parece que o sexo ou os atributos importam…", "Geschlecht oder Werte scheinen wichtig zu sein…", "Похоже, важны пол или характеристики…") }
    var hintSpecial: String { t("특별한 경험이 필요할 것 같다…", "It seems to need a special experience…", "特別な経験が必要そう…", "Parece que necesita una experiencia especial…", "Il faut sans doute une expérience particulière…", "Parece que precisa de uma experiência especial…", "Dafür braucht es wohl ein besonderes Erlebnis…", "Похоже, нужен особый опыт…") }

    func condFriendship(_ n: Int) -> String { t("친밀도 \(n) 이상", "Friendship \(n)+", "なかよし度 \(n) 以上", "Amistad \(n)+", "Amitié \(n)+", "Amizade \(n)+", "Freundschaft \(n)+", "Дружба \(n)+") }
    func condMove(_ move: String, level: Int) -> String {
        t("\(move) 습득(Lv.\(level))", "Learns \(move) (Lv.\(level))", "\(move) を覚える(Lv.\(level))", "Aprende \(move) (Nv. \(level))", "Apprend \(move) (N. \(level))", "Aprende \(move) (Nv. \(level))", "Lernt \(move) (Lv. \(level))", "Выучивает \(move) (ур. \(level))")
    }
    var condDay: String { t("낮(06~18시)", "Daytime (06-18h)", "昼(6〜18時)", "De día (6-18 h)", "Le jour (6-18 h)", "De dia (6-18 h)", "Tagsüber (6-18 Uhr)", "Днём (6-18 ч)") }
    var condNight: String { t("밤(18~06시)", "Night (18-06h)", "夜(18〜6時)", "De noche (18-6 h)", "La nuit (18-6 h)", "De noite (18-6 h)", "Nachts (18-6 Uhr)", "Ночью (18-6 ч)") }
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
    var condShed: String { t("파티나 박스에 빈 칸이 있으면 껍질몬도 생긴다", "A free party or box slot also gets a Shedinja", "手持ちかボックスに空きがあればヌケニンも生まれる", "Con un hueco libre en el equipo o una caja también nace un Shedinja", "Une place libre dans l’équipe ou une boîte accueille aussi un Munja", "Com uma vaga livre na equipe ou numa caixa também nasce um Shedinja", "Ein freier Platz im Team oder in einer Box bekommt zusätzlich ein Shedinja", "Свободное место в команде или боксе получит ещё и Шединджа") }
    func condReleased(_ n: Int) -> String { t("같은 종 \(n)마리 내보내기", "Release \(n) of the same species", "同じ種類を\(n)匹逃がす", "Liberar \(n) de la misma especie", "Relâcher \(n) de la même espèce", "Soltar \(n) da mesma espécie", "\(n) der gleichen Art freilassen", "Отпустить \(n) той же породы") }
    func condUsageSegments(_ n: Int) -> String { t("대표로 토큰을 쓴 5시간 구간 \(n)개", "\(n) five-hour segments with tokens used as the representative", "代表でトークンを使った5時間区間が\(n)個", "\(n) tramos de 5 horas con tokens como representante", "\(n) tranches de 5 h avec des tokens comme représentant", "\(n) intervalos de 5 horas com tokens como representante", "\(n) Fünf-Stunden-Abschnitte mit Tokens als Repräsentant", "\(n) пятичасовых отрезков с токенами в роли главного") }
    func condHeavySegments(_ n: Int) -> String { t("대표로 5시간 한도의 절반 이상을 쓴 구간 \(n)개", "\(n) five-hour segments with half the limit used as the representative", "代表で5時間の上限の半分以上を使った区間が\(n)個", "\(n) tramos de 5 horas con la mitad del límite usada como representante", "\(n) tranches de 5 h avec la moitié de la limite utilisée comme représentant", "\(n) intervalos de 5 horas com metade do limite usada como representante", "\(n) Fünf-Stunden-Abschnitte mit mindestens halbem Limit als Repräsentant", "\(n) пятичасовых отрезков с половиной лимита в роли главного") }
    func condFullSegments(_ n: Int) -> String { t("대표로 5시간 한도 100%에 닿은 구간 \(n)개", "\(n) five-hour segments that hit 100% of the limit as the representative", "代表で5時間の上限の100%に達した区間が\(n)個", "\(n) tramos de 5 horas que llegaron al 100 % del límite como representante", "\(n) tranches de 5 h ayant atteint 100 % de la limite comme représentant", "\(n) intervalos de 5 horas que atingiram 100% do limite como representante", "\(n) Fünf-Stunden-Abschnitte mit 100 % des Limits als Repräsentant", "\(n) пятичасовых отрезков со 100% лимита в роли главного") }
    func condFullWeeks(_ n: Int) -> String { t("대표로 주간 한도 100%에 \(n)번 도달", "Reach 100% of the weekly limit \(n)x as the representative", "代表で週間上限の100%に\(n)回到達", "Llegar \(n)× al 100 % del límite semanal como representante", "Atteindre \(n)× 100 % de la limite hebdomadaire comme représentant", "Atingir \(n)× 100% do limite semanal como representante", "\(n)× 100 % des Wochenlimits als Repräsentant erreichen", "Достичь 100% недельного лимита \(n)× в роли главного") }
    func condPartyReleases(_ n: Int) -> String { t("파티에 있는 동안 다른 포켓몬 \(n)마리 내보내기", "Release \(n) other Pokémon while in the party", "手持ちにいる間に他のポケモンを\(n)匹逃がす", "Liberar \(n) Pokémon más mientras está en el equipo", "Relâcher \(n) autres Pokémon pendant qu’il est dans l’équipe", "Soltar \(n) outros Pokémon enquanto estiver na equipe", "\(n) andere Pokémon freilassen, solange es im Team ist", "Отпустить \(n) других покемонов, пока он в команде") }
    var condPeatBlock: String { t("보름달 밤에 피트블록", "Peat Block on a full-moon night", "満月の夜にピートブロック", "Bloque de Turba en una noche de luna llena", "Bloc de Tourbe une nuit de pleine lune", "Peat Block em uma noite de lua cheia", "Torfblock in einer Vollmondnacht", "Peat Block в полнолуние ночью") }

    /// The only species a condition names (Mantyke: Remoraid); anything else would read as its number.
    func speciesLabel(_ id: Int) -> String {
        switch id {
        case 223: return t("총어", "Remoraid", "テッポウオ", "Remoraid", "Rémoraid", "Remoraid", "Remoraid", "Remoraid")
        default: return "#\(id)"
        }
    }

    // MARK: Evolution section of the detail view

    var evolutionTitle: String { t("진화", "Evolution", "進化", "Evolución", "Évolution", "Evolução", "Entwicklung", "Эволюция") }
    var evolutionTrade: String { t("교환", "Trade", "交換", "Intercambio", "Échange", "Troca", "Tausch", "Обмен") }
    var evolutionUnknown: String { "???" }
    var evolutionInBag: String { t("가방에 있음", "in bag", "バッグにあり", "en la mochila", "dans le sac", "na bolsa", "im Beutel", "в сумке") }
    var evolutionEverstone: String { t("변함없는돌을 지니고 있어 진화하지 않는다", "Holding an Everstone, it will not evolve", "かわらずのいしを持っているので進化しない", "Lleva una Piedra Eterna, no evolucionará", "Tient une Pierre Stase, elle n’évoluera pas", "Está com uma Pedra Eterna, não evoluirá", "Trägt einen Ewigstein und entwickelt sich nicht", "Держит Вечный камень и не эволюционирует") }
    var shedinjaAppearedTitle: String { t("껍질몬 출현!", "A Shedinja appeared!", "ヌケニンが現れた！", "¡Ha aparecido un Shedinja!", "Un Munja est apparu !", "Um Shedinja apareceu!", "Ein Shedinja ist erschienen!", "Появился Шединджа!") }
    func shedinjaAppearedBody(_ name: String) -> String { t("\(name)이(가) 진화하며 빈 칸에 껍질몬이 생겼어요.", "\(name) evolved and left a Shedinja in the free slot.", "\(name)が進化して、空きにヌケニンが生まれました。", "\(name) evolucionó y dejó un Shedinja en el hueco libre.", "\(name) a évolué et un Munja a pris la place libre.", "\(name) evoluiu e deixou um Shedinja na vaga livre.", "\(name) hat sich entwickelt und ein Shedinja nahm den freien Platz.", "\(name) эволюционировал, и на свободном месте появился Шединджа.") }
}
