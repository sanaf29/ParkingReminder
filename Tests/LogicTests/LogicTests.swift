import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import ParkingLogic

final class LogicTests: XCTestCase {
    private func at(_ minutes: Double) -> Date { Date(timeIntervalSince1970: 1_000_000 + minutes * 60) }
    private func s(_ minutes: Double, _ kind: MotionSample.Kind) -> MotionSample { .init(date: at(minutes), kind: kind) }

    func testGettingOutOfTheCarIsParking() {
        var d = ParkingDetector()
        XCTAssertNil(d.add(s(0, .driving)))
        XCTAssertNil(d.add(s(10, .still)))
        XCTAssertEqual(d.add(s(11, .onFoot)), at(11))
        XCTAssertFalse(d.isDriving)
        XCTAssertNil(d.add(s(12, .onFoot)), "asks only once")
    }

    func testShortStopIsNotParking() {
        var d = ParkingDetector()
        _ = d.add(s(0, .driving))
        _ = d.add(s(5, .still))
        XCTAssertNil(d.check(at: at(8)))
        XCTAssertNil(d.add(s(8, .driving)))
        XCTAssertNil(d.check(at: at(30)))
        XCTAssertTrue(d.isDriving)
    }

    func testStayingInTheCarCountsAfterFourMinutes() {
        var d = ParkingDetector()
        _ = d.add(s(0, .driving))
        _ = d.add(s(5, .still))
        XCTAssertEqual(d.check(at: at(9)), at(5))
    }

    func testNotMovingWhileSensorSaysDriving() {
        var d = ParkingDetector()
        _ = d.add(s(0, .driving))
        d.addSpeed(12, at: at(5))
        d.addSpeed(0, at: at(14))
        XCTAssertNil(d.check(at: at(14)))
        XCTAssertEqual(d.check(at: at(15)), at(5))
    }

    func testMovingFastOverridesStill() {
        var d = ParkingDetector()
        _ = d.add(s(0, .driving))
        _ = d.add(s(2, .still))
        d.addSpeed(20, at: at(4))
        XCTAssertNil(d.check(at: at(7)))
    }

    func testWalkingOrBlipsAreIgnored() {
        var d = ParkingDetector()
        XCTAssertNil(d.add(s(0, .onFoot)))
        XCTAssertNil(d.add(s(1, .driving)))
        XCTAssertNil(d.add(s(1.5, .onFoot)))
        XCTAssertNil(d.add(s(9, .still)))
        XCTAssertNil(d.check(at: at(60)))
    }

    func testReplay() {
        let trip = [s(0, .driving), s(10, .onFoot)]
        XCTAssertEqual(ParkingDetector.replay(trip, now: at(12)).parkedAt, at(10))
        let droveOff = ParkingDetector.replay(trip + [s(20, .driving)], now: at(21))
        XCTAssertNil(droveOff.parkedAt)
        XCTAssertTrue(droveOff.detector.isDriving)
        XCTAssertTrue(ParkingDetector.replay([s(0, .driving)], now: at(40)).detector.isDriving, "long steady drive")
        XCTAssertNil(ParkingDetector.replay([], now: at(0)).parkedAt)
    }

    func testGoogleRequest() throws {
        let r = GoogleParkingLookup.makeRequest(latitude: 1.5, longitude: 2.5, apiKey: "K", bundleID: "B")
        XCTAssertEqual(r.httpMethod, "POST")
        XCTAssertEqual(r.value(forHTTPHeaderField: "X-Goog-Api-Key"), "K")
        XCTAssertEqual(r.value(forHTTPHeaderField: "X-Ios-Bundle-Identifier"), "B")
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: r.httpBody ?? Data()) as? [String: Any])
        XCTAssertEqual(body["rankPreference"] as? String, "DISTANCE")
    }

    func testGoogleAnswers() {
        func parse(_ json: String, _ status: Int = 200) -> GoogleParkingLookup.Result {
            GoogleParkingLookup.parse(Data(json.utf8), status: status)
        }
        XCTAssertEqual(parse(#"{"places":[{"displayName":{"text":"Main St Garage","languageCode":"en"}}]}"#), .found("Main St Garage"))
        XCTAssertEqual(parse("{}"), .nothingNearby)
        XCTAssertEqual(parse(#"{"error":{"code":403,"message":"Key blocked"}}"#, 403), .failed("Key blocked"))
        XCTAssertEqual(parse("<html>", 502), .failed("Google sent an answer the app could not read (code 502)."))
    }
}
