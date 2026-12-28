import Foundation

struct PokerusNotification: Equatable {
    let title: String
    let body: String
}

/// The mark's hover bubble: the detail line and what it does.
struct PokerusHelp: Equatable {
    let title: String
    let effect: String
}

/// The words of Pokérus (#117): the mark's letters, the detail line (also the hover bubble's title) and the notifications.
enum PokerusText {
    /// The same letters in every language.
    static let badge = "PKRS"

    static func detail(for status: PokerusStatus, l: L) -> String {
        switch status {
        case .infected(_, let left): l.pokerusInfectedDetail(daysLeft: left)
        case .cured: l.pokerusCuredDetail
        }
    }

    /// The detail line of an individual by id (party slot id or box profile instance id); nil = none to show.
    static func detail(slotID: String?, in state: CompanionState, l: L) -> String? {
        slotID.flatMap { state.individual(id: $0)?.pokerus }.map { detail(for: $0, l: l) }
    }

    static func help(slotID: String?, in state: CompanionState, l: L) -> PokerusHelp? {
        slotID.flatMap { state.individual(id: $0)?.pokerus }.map {
            PokerusHelp(title: detail(for: $0, l: l), effect: l.pokerusEffect($0))
        }
    }

    /// One notification per kind present, onset first. `names`: slot id -> display name. Cured is not announced.
    static func notifications(for events: [PokerusEvent], names: [String: String], l: L) -> [PokerusNotification] {
        var onset: [String] = [], spread: [String] = []
        for event in events {
            switch event {
            case .onset(let id): names[id].map { onset.append($0) }
            case .spread(_, let to): names[to].map { spread.append($0) }
            case .cured: break
            }
        }
        var result: [PokerusNotification] = []
        if !onset.isEmpty { result.append(.init(title: l.pokerusOnsetTitle, body: l.pokerusOnsetBody(onset.joined(separator: ", ")))) }
        if !spread.isEmpty { result.append(.init(title: l.pokerusSpreadTitle, body: l.pokerusSpreadBody(spread.joined(separator: ", ")))) }
        return result
    }
}

extension L {
    func pokerusInfectedDetail(daysLeft n: Int) -> String {
        t("포케러스 · \(n)일 남음", "Pokérus · \(n) day\(n == 1 ? "" : "s") left", "ポケルス · 残り\(n)日", "Pokérus · quedan \(n) día\(n == 1 ? "" : "s")",
          "Pokérus · \(n) jour\(n == 1 ? "" : "s") restant\(n == 1 ? "" : "s")", "Pokérus · \(n) dia\(n == 1 ? "" : "s") restante\(n == 1 ? "" : "s")",
          "Pokérus · noch \(n) Tag\(n == 1 ? "" : "e")", "Покерус · осталось дней: \(n)")
    }
    var pokerusCuredDetail: String { t("포케러스 완치", "Pokérus cured", "ポケルス 完治", "Pokérus curado", "Pokérus guéri", "Pokérus curado", "Pokérus geheilt", "Покерус вылечен") }
    func pokerusEffect(_ status: PokerusStatus) -> String {
        switch status {
        case .infected:
            t("걸려 있는 동안 경험치를 2배로 받는다.", "Earns double experience while infected.", "かかっている間、経験値が2倍になる。",
              "Gana el doble de experiencia mientras lo tenga.", "Gagne le double d’expérience tant qu’il est infecté.",
              "Ganha o dobro de experiência enquanto estiver infectado.", "Erhält doppelte Erfahrung, solange es infiziert ist.", "Пока он длится, опыт удваивается.")
        case .cured:
            t("다시 걸리지 않는다.", "Cannot catch it again.", "二度とかからない。", "No vuelve a contagiarse.", "Ne peut plus l’attraper.",
              "Não pega de novo.", "Steckt sich nicht erneut an.", "Повторно не заразится.")
        }
    }
    var pokerusOnsetTitle: String { t("포케러스!", "Pokérus!", "ポケルス！", "¡Pokérus!", "Pokérus !", "Pokérus!", "Pokérus!", "Покерус!") }
    func pokerusOnsetBody(_ names: String) -> String {
        t("\(names)이(가) 포케러스에 걸렸습니다. 걸려 있는 동안 경험치를 2배로 받습니다.", "\(names) caught Pokérus. It earns double experience while infected.",
          "\(names)はポケルスにかかった！ かかっている間、経験値が2倍になる。", "\(names) contrajo Pokérus. Gana el doble de experiencia mientras lo tenga.",
          "\(names) a attrapé le Pokérus. Il gagne le double d’expérience tant qu’il est infecté.", "\(names) pegou Pokérus. Ganha o dobro de experiência enquanto estiver infectado.",
          "\(names) hat sich mit Pokérus angesteckt. Solange es infiziert ist, erhält es doppelte Erfahrung.", "Покерус у \(names). Пока он длится, опыт удваивается.")
    }
    var pokerusSpreadTitle: String { t("포케러스 전염", "Pokérus spread", "ポケルスがうつった", "Pokérus contagiado", "Pokérus transmis", "Pokérus transmitido", "Pokérus übertragen", "Покерус передался") }
    func pokerusSpreadBody(_ names: String) -> String {
        t("포케러스가 \(names)에게 옮았습니다.", "Pokérus spread to \(names).", "ポケルスが\(names)にうつりました。", "El Pokérus se contagió a \(names).",
          "Le Pokérus s’est transmis à \(names).", "O Pokérus passou para \(names).", "Pokérus hat sich auf \(names) übertragen.", "Покерус передался: \(names).")
    }
}
