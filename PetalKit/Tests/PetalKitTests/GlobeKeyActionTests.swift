import ShortcutClient
import Testing

struct GlobeKeyActionTests {
    @Test
    func `AppleFnUsageType reads 0 to 3 as the Globe key actions inferred from the order of its menu in Keyboard settings, and other values as unknown`() {
        #expect((-1...4).map(GlobeKeyAction.init(rawValue:)) == [nil, .nothing, .changeInputSource, .showEmojiAndSymbols, .startDictation, nil])
    }
}
