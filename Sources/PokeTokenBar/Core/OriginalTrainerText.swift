import Foundation

enum OriginalTrainerText {
    /// "Original Trainer <name>". Nil = my own individual (my trainer name); an empty recorded name reads as unknown.
    static func line(for original: OriginalTrainer?, myName: String, l: L) -> String {
        let name = original.map { $0.name.isEmpty ? l.trainerUnknown : $0.name } ?? myName
        return "\(l.originalTrainerLabel) \(name)"
    }
}
