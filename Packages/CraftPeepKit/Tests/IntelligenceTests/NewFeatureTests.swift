import Domain
import Testing

@Suite struct NewFeatureTests {
    @Test func newOnlyInItsReleaseSeriesAndUntilUsed() {
        let feature = NewFeature.pageSources
        #expect(feature.isNew(appVersion: "0.6.0", seen: []))
        #expect(feature.isNew(appVersion: "0.6.3", seen: []))
        #expect(!feature.isNew(appVersion: "0.6.0", seen: [feature.rawValue]))
        #expect(!feature.isNew(appVersion: "0.7.0", seen: []))
        #expect(!feature.isNew(appVersion: "0.5.1", seen: []))
        #expect(!feature.isNew(appVersion: "", seen: []))
        #expect(!feature.isNew(appVersion: "dev", seen: []))
    }

    @Test func everyFeatureHasAVersion() {
        for feature in NewFeature.allCases {
            #expect(feature.isNew(appVersion: feature.introducedIn, seen: []))
        }
    }
}
