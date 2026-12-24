import Foundation

enum OriginalTrainerText {
    /// "Original Trainer <name>". Nil = my own individual (my trainer name); an empty recorded name reads as unknown.
    static func line(for original: OriginalTrainer?, myName: String, l: L) -> String {
        let p = parts(for: original, myName: myName, l: l)
        return "\(p.label) \(p.name)"
    }

    /// The same text split into the label and the trainer's name (the Home card shows them on two lines).
    static func parts(for original: OriginalTrainer?, myName: String, l: L) -> (label: String, name: String) {
        (l.originalTrainerLabel, original.map { $0.name.isEmpty ? l.trainerUnknown : $0.name } ?? myName)
    }
}
