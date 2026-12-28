/// What makes this fork its own app (D63). `scripts/build-app.sh` writes the same values into the bundle.
enum AppIdentity {
    static let name = "PokeTokenBarV2"
    static let bundleID = "io.github.bbabi0901.poketokenbarv2"
    static let urlScheme = "poketokenbarv2"
    static let repositoryURL = "https://github.com/bbabi0901/PokeTokenBarV2"

    /// The app this is a fork of. `officialName` is also its Application Support folder name.
    static let originalRepositoryURL = "https://github.com/chattymin/PokeTokenBar"
    static let officialName = "PokeTokenBar"
    static let officialBundleID = "io.github.chattymin.poketokenbar"
}
