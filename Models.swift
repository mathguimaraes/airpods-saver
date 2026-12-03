/// What differs between AirPods models. Product IDs come from community lists; Apple doesn't publish them.
struct AirPodsModel {
    let name: String
    let icon: String
    /// Headphones with one battery and no case reading.
    var overEar = false
    /// The Off listening mode is hidden until it's enabled in the AirPods settings.
    var offNeedsEnabling = false
    /// Features the app can't change, with where to turn each one off.
    let manual: [(name: String, place: String)]

    private static let spatial = (name: "Spatial Audio", place: "Control Center → Sound")
    private static let volume = (name: "Personalized Volume", place: "AirPods settings")
    private static let conversation = (name: "Conversation Awareness", place: "AirPods settings")
    private static let gestures = (name: "Head Gestures", place: "iPhone → AirPods settings")
    private static let sleep = (name: "Pause When Falling Asleep", place: "iPhone → AirPods settings")
    private static let heart = (name: "Heart Rate", place: "iPhone → AirPods settings")

    private static let pro2 = AirPodsModel(name: "AirPods Pro 2", icon: "airpods.pro", offNeedsEnabling: true,
                                           manual: [conversation, volume, spatial, gestures, sleep])
    private static let max = AirPodsModel(name: "AirPods Max", icon: "airpods.max", overEar: true, manual: [spatial])

    static let all: [Int: AirPodsModel] = [
        0x2013: AirPodsModel(name: "AirPods 3", icon: "airpods.gen3", manual: [spatial]),
        0x2019: AirPodsModel(name: "AirPods 4", icon: "airpods.gen4", manual: [volume, spatial, gestures, sleep]),
        0x201B: AirPodsModel(name: "AirPods 4 (ANC)", icon: "airpods.gen4",
                             manual: [conversation, volume, spatial, gestures, sleep]),
        0x200E: AirPodsModel(name: "AirPods Pro", icon: "airpods.pro", manual: [spatial]),
        0x2014: pro2,
        0x2024: pro2,
        0x2027: AirPodsModel(name: "AirPods Pro 3", icon: "airpods.pro", offNeedsEnabling: true,
                             manual: [conversation, volume, spatial, gestures, sleep, heart]),
        0x200A: max,
        0x201F: max,
    ]

    /// Each model keeps its own history. AirPods 4 (ANC) keeps the original file name.
    static func historyFileName(_ id: Int) -> String {
        id == 0x201B ? "history.json" : "history-\(String(id, radix: 16)).json"
    }
}
