import Testing
@testable import LyricsSources

struct QQUnwrapTests {
    /// QQ leaves `"` unescaped inside LyricContent (After Hours credits:
    /// `Jason "DaHeala" Quenneville`); the value must run to the last `"/>`.
    @Test func unescapedQuotesDoNotTruncate() {
        let xml = """
        <?xml version="1.0" encoding="utf-8"?>
        <QrcInfos>
        <LyricInfo LyricCount="1">
        <Lyric_1 LyricType="1" LyricContent="[0,900]Jason(0,300) (300,300)"(600,100)DaHeala(700,100)"(800,100)
        [1000,500]Next(1000,500)
        "/>
        </LyricInfo>
        </QrcInfos>
        """
        let inner = QQQrcDecrypter.unwrapLyricXML(xml)
        #expect(inner.hasPrefix("[0,900]Jason"))
        #expect(inner.contains("[1000,500]Next(1000,500)"))
        #expect(!inner.contains("</LyricInfo>"))
    }

    @Test func plainContentPassesThrough() {
        #expect(QQQrcDecrypter.unwrapLyricXML("[0,100]a(0,100)") == "[0,100]a(0,100)")
    }
}
