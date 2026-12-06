import CapiCore
import Foundation
import XCTest

final class CalculatorTests: XCTestCase {
    // Fixed reference instant: 2026-06-15 12:00:00 UTC
    private var fixedNow: Date {
        Date(timeIntervalSince1970: 1_781_524_800)
    }

    // MARK: - Negative / Nil Cases

    func testBareSingleNumbersReturnNil() {
        XCTAssertNil(CalculatorEngine.evaluate("42"))
        XCTAssertNil(CalculatorEngine.evaluate("3.14"))
        XCTAssertNil(CalculatorEngine.evaluate("2026"))
        XCTAssertNil(CalculatorEngine.evaluate("-42"))
        XCTAssertNil(CalculatorEngine.evaluate("+100"))
        XCTAssertNil(CalculatorEngine.evaluate("(42)"))
        XCTAssertNil(CalculatorEngine.evaluate("12345"))
        XCTAssertNil(CalculatorEngine.evaluate("999999999"))
        XCTAssertNil(CalculatorEngine.evaluate("0000000001"))
        XCTAssertNil(CalculatorEngine.evaluate("4102444801"))
        XCTAssertNil(CalculatorEngine.evaluate("5000000000"))
        XCTAssertNil(CalculatorEngine.evaluate("4102444800001"))
        XCTAssertNil(CalculatorEngine.evaluate("0xff20"))
    }

    func testOrdinaryQueriesAndInvalidExpressionsReturnNil() {
        XCTAssertNil(CalculatorEngine.evaluate(""))
        XCTAssertNil(CalculatorEngine.evaluate("   \t\n "))
        XCTAssertNil(CalculatorEngine.evaluate("wx"))
        XCTAssertNil(CalculatorEngine.evaluate("clip"))
        XCTAssertNil(CalculatorEngine.evaluate("why is my mac hot"))
        XCTAssertNil(CalculatorEngine.evaluate("e"))
        XCTAssertNil(CalculatorEngine.evaluate("pi"))
        XCTAssertNil(CalculatorEngine.evaluate("now"))
        XCTAssertNil(CalculatorEngine.evaluate("today"))
        XCTAssertNil(CalculatorEngine.evaluate("1 / 0"))
        XCTAssertNil(CalculatorEngine.evaluate("10 % 0"))
        XCTAssertNil(CalculatorEngine.evaluate("sqrt(-1)"))
        XCTAssertNil(CalculatorEngine.evaluate("log(0)"))
        XCTAssertNil(CalculatorEngine.evaluate("log(-10)"))
        XCTAssertNil(CalculatorEngine.evaluate("ln(0)"))
        XCTAssertNil(CalculatorEngine.evaluate("tan(pi / 2)"))
        XCTAssertNil(CalculatorEngine.evaluate("10 +"))
        XCTAssertNil(CalculatorEngine.evaluate("(1 + 2"))
        XCTAssertNil(CalculatorEngine.evaluate("1 + 2)"))
        XCTAssertNil(CalculatorEngine.evaluate("sqrt()"))
        XCTAssertNil(CalculatorEngine.evaluate("10 km to kg"))
        XCTAssertNil(CalculatorEngine.evaluate("100 c to mb"))
        XCTAssertNil(CalculatorEngine.evaluate("now in atlantis"))
    }

    // MARK: - Math Expressions

    func testBasicArithmeticAndPrecedence() throws {
        let r1 = try XCTUnwrap(CalculatorEngine.evaluate("2 + 3 * 4"))
        XCTAssertEqual(r1.formattedValue, "14")
        XCTAssertEqual(r1.copyValue, "14")
        XCTAssertEqual(r1.categoryBadge, "计算")

        let r2 = try XCTUnwrap(CalculatorEngine.evaluate("(2 + 3) * 4"))
        XCTAssertEqual(r2.copyValue, "20")

        let r3 = try XCTUnwrap(CalculatorEngine.evaluate("10 × 5 ÷ 2"))
        XCTAssertEqual(r3.copyValue, "25")

        let r4 = try XCTUnwrap(CalculatorEngine.evaluate("17 % 5"))
        XCTAssertEqual(r4.copyValue, "2")

        let r5 = try XCTUnwrap(CalculatorEngine.evaluate("-5 + 3"))
        XCTAssertEqual(r5.copyValue, "-2")

        let r6 = try XCTUnwrap(CalculatorEngine.evaluate("-(2 + 3) * -4"))
        XCTAssertEqual(r6.copyValue, "20")

        let r7 = try XCTUnwrap(CalculatorEngine.evaluate("1000 * 1234.5"))
        XCTAssertEqual(r7.formattedValue, "1,234,500")
        XCTAssertEqual(r7.copyValue, "1234500")
    }

    func testFloatingPointNoiseAndExponentiation() throws {
        let floatSum = try XCTUnwrap(CalculatorEngine.evaluate("0.1 + 0.2"))
        XCTAssertEqual(floatSum.formattedValue, "0.3")
        XCTAssertEqual(floatSum.copyValue, "0.3")

        let pow1 = try XCTUnwrap(CalculatorEngine.evaluate("2 ^ 10"))
        XCTAssertEqual(pow1.formattedValue, "1,024")
        XCTAssertEqual(pow1.copyValue, "1024")

        let pow2 = try XCTUnwrap(CalculatorEngine.evaluate("2 ** 10"))
        XCTAssertEqual(pow2.copyValue, "1024")

        // Right-associative: 2 ^ (3 ^ 2) = 2 ^ 9 = 512
        let rightAssoc = try XCTUnwrap(CalculatorEngine.evaluate("2 ^ 3 ^ 2"))
        XCTAssertEqual(rightAssoc.copyValue, "512")

        let unaryPow1 = try XCTUnwrap(CalculatorEngine.evaluate("-2 ^ 2"))
        XCTAssertEqual(unaryPow1.copyValue, "-4")

        let unaryPow2 = try XCTUnwrap(CalculatorEngine.evaluate("(-2) ^ 2"))
        XCTAssertEqual(unaryPow2.copyValue, "4")

        let negExp = try XCTUnwrap(CalculatorEngine.evaluate("2 ^ -3"))
        XCTAssertEqual(negExp.copyValue, "0.125")

        let hexAdd = try XCTUnwrap(CalculatorEngine.evaluate("0xff + 1"))
        XCTAssertEqual(hexAdd.copyValue, "256")
    }

    func testConstantsAndFunctions() throws {
        let twoPi = try XCTUnwrap(CalculatorEngine.evaluate("2 * pi"))
        XCTAssertEqual(Double(twoPi.copyValue) ?? 0, 2 * Double.pi, accuracy: 1e-9)

        let implicitTwoPi = try XCTUnwrap(CalculatorEngine.evaluate("2pi"))
        XCTAssertEqual(Double(implicitTwoPi.copyValue) ?? 0, 2 * Double.pi, accuracy: 1e-9)

        let lnE = try XCTUnwrap(CalculatorEngine.evaluate("ln(e)"))
        XCTAssertEqual(lnE.copyValue, "1")

        let log1000 = try XCTUnwrap(CalculatorEngine.evaluate("log(1000)"))
        XCTAssertEqual(log1000.copyValue, "3")

        let sqrtVal = try XCTUnwrap(CalculatorEngine.evaluate("sqrt(144)"))
        XCTAssertEqual(sqrtVal.copyValue, "12")

        let absVal = try XCTUnwrap(CalculatorEngine.evaluate("abs(-42.5)"))
        XCTAssertEqual(absVal.copyValue, "42.5")

        let sinHalfPi = try XCTUnwrap(CalculatorEngine.evaluate("sin(pi / 2)"))
        XCTAssertEqual(sinHalfPi.copyValue, "1")

        let sinPi = try XCTUnwrap(CalculatorEngine.evaluate("sin(pi)"))
        XCTAssertEqual(sinPi.copyValue, "0")

        let cosZero = try XCTUnwrap(CalculatorEngine.evaluate("cos(0)"))
        XCTAssertEqual(cosZero.copyValue, "1")

        let cosHalfPi = try XCTUnwrap(CalculatorEngine.evaluate("cos(pi / 2)"))
        XCTAssertEqual(cosHalfPi.copyValue, "0")

        let tanQuarterPi = try XCTUnwrap(CalculatorEngine.evaluate("tan(pi / 4)"))
        XCTAssertEqual(tanQuarterPi.copyValue, "1")

        let roundVal = try XCTUnwrap(CalculatorEngine.evaluate("round(3.6)"))
        XCTAssertEqual(roundVal.copyValue, "4")

        let floorVal = try XCTUnwrap(CalculatorEngine.evaluate("floor(3.9)"))
        XCTAssertEqual(floorVal.copyValue, "3")

        let ceilVal = try XCTUnwrap(CalculatorEngine.evaluate("ceil(3.1)"))
        XCTAssertEqual(ceilVal.copyValue, "4")
    }

    func testPercentageExpressions() throws {
        let pctOf = try XCTUnwrap(CalculatorEngine.evaluate("20% of 350"))
        XCTAssertEqual(pctOf.formattedValue, "70")
        XCTAssertEqual(pctOf.copyValue, "70")

        let addPct = try XCTUnwrap(CalculatorEngine.evaluate("120 + 15%"))
        XCTAssertEqual(addPct.formattedValue, "138")
        XCTAssertEqual(addPct.copyValue, "138")

        let subPct = try XCTUnwrap(CalculatorEngine.evaluate("200 - 10%"))
        XCTAssertEqual(subPct.formattedValue, "180")
        XCTAssertEqual(subPct.copyValue, "180")

        let chainedPct = try XCTUnwrap(CalculatorEngine.evaluate("100 + 10% - 10%"))
        XCTAssertEqual(chainedPct.copyValue, "99")

        let combinedPctOf = try XCTUnwrap(CalculatorEngine.evaluate("10 + 20% of 350"))
        XCTAssertEqual(combinedPctOf.copyValue, "80")

        let multPct = try XCTUnwrap(CalculatorEngine.evaluate("350 * 20%"))
        XCTAssertEqual(multPct.copyValue, "70")

        let decimalPctOf = try XCTUnwrap(CalculatorEngine.evaluate("12.5% of 800"))
        XCTAssertEqual(decimalPctOf.copyValue, "100")
    }

    // MARK: - Programmer Radix Conversions

    func testRadixConversions() throws {
        let hexToDec = try XCTUnwrap(CalculatorEngine.evaluate("0xff20 to dec"))
        XCTAssertEqual(hexToDec.formattedValue, "65,312")
        XCTAssertEqual(hexToDec.copyValue, "65312")
        XCTAssertEqual(hexToDec.categoryBadge, "进制转换")

        let hexInDec = try XCTUnwrap(CalculatorEngine.evaluate("0XFF20 in DEC"))
        XCTAssertEqual(hexInDec.copyValue, "65312")

        let hexArrowDecimal = try XCTUnwrap(CalculatorEngine.evaluate("0xff20 -> decimal"))
        XCTAssertEqual(hexArrowDecimal.copyValue, "65312")

        let decToHex = try XCTUnwrap(CalculatorEngine.evaluate("255 to hex"))
        XCTAssertEqual(decToHex.formattedValue, "0xFF")
        XCTAssertEqual(decToHex.copyValue, "0xFF")

        let decAsHexadecimal = try XCTUnwrap(CalculatorEngine.evaluate("255 as hexadecimal"))
        XCTAssertEqual(decAsHexadecimal.copyValue, "0xFF")

        let decInBin = try XCTUnwrap(CalculatorEngine.evaluate("42 in bin"))
        XCTAssertEqual(decInBin.formattedValue, "0b101010")
        XCTAssertEqual(decInBin.copyValue, "0b101010")

        let decToBinary = try XCTUnwrap(CalculatorEngine.evaluate("42 to binary"))
        XCTAssertEqual(decToBinary.copyValue, "0b101010")

        let binToDec = try XCTUnwrap(CalculatorEngine.evaluate("0b101010 to dec"))
        XCTAssertEqual(binToDec.copyValue, "42")

        let decToOct = try XCTUnwrap(CalculatorEngine.evaluate("64 to oct"))
        XCTAssertEqual(decToOct.formattedValue, "0o100")
        XCTAssertEqual(decToOct.copyValue, "0o100")

        let decToOctal = try XCTUnwrap(CalculatorEngine.evaluate("64 as octal"))
        XCTAssertEqual(decToOctal.copyValue, "0o100")

        let octToDec = try XCTUnwrap(CalculatorEngine.evaluate("0o755 to dec"))
        XCTAssertEqual(octToDec.copyValue, "493")

        let negHex = try XCTUnwrap(CalculatorEngine.evaluate("-42 to hex"))
        XCTAssertEqual(negHex.copyValue, "-0x2A")

        let uint64Max = try XCTUnwrap(CalculatorEngine.evaluate("0xffffffffffffffff to dec"))
        XCTAssertEqual(uint64Max.copyValue, "18446744073709551615")
    }

    // MARK: - Offline Unit Conversions

    func testLengthConversions() throws {
        let kmToM = try XCTUnwrap(CalculatorEngine.evaluate("5 km to m"))
        XCTAssertEqual(kmToM.formattedValue, "5,000 m")
        XCTAssertEqual(kmToM.copyValue, "5000")
        XCTAssertEqual(kmToM.categoryBadge, "单位换算")

        let mToCm = try XCTUnwrap(CalculatorEngine.evaluate("1.5 m in cm"))
        XCTAssertEqual(mToCm.formattedValue, "150 cm")
        XCTAssertEqual(mToCm.copyValue, "150")

        let cmToMm = try XCTUnwrap(CalculatorEngine.evaluate("2.5 cm -> mm"))
        XCTAssertEqual(cmToMm.formattedValue, "25 mm")
        XCTAssertEqual(cmToMm.copyValue, "25")

        let miToKm = try XCTUnwrap(CalculatorEngine.evaluate("1 mi as km"))
        XCTAssertEqual(miToKm.formattedValue, "1.609344 km")
        XCTAssertEqual(miToKm.copyValue, "1.609344")

        // Disambiguating "in" as both connector and inches unit
        let ftInInches = try XCTUnwrap(CalculatorEngine.evaluate("10 ft in in"))
        XCTAssertEqual(ftInInches.formattedValue, "120 in")
        XCTAssertEqual(ftInInches.copyValue, "120")

        let inchesInFt = try XCTUnwrap(CalculatorEngine.evaluate("12 in in ft"))
        XCTAssertEqual(inchesInFt.formattedValue, "1 ft")
        XCTAssertEqual(inchesInFt.copyValue, "1")

        let inchesToCm = try XCTUnwrap(CalculatorEngine.evaluate("10 in = cm"))
        XCTAssertEqual(inchesToCm.formattedValue, "25.4 cm")
        XCTAssertEqual(inchesToCm.copyValue, "25.4")
    }

    func testWeightConversions() throws {
        let kgToG = try XCTUnwrap(CalculatorEngine.evaluate("2.5 kg to g"))
        XCTAssertEqual(kgToG.formattedValue, "2,500 g")
        XCTAssertEqual(kgToG.copyValue, "2500")

        let lbToOz = try XCTUnwrap(CalculatorEngine.evaluate("1 lb to oz"))
        XCTAssertEqual(lbToOz.formattedValue, "16 oz")
        XCTAssertEqual(lbToOz.copyValue, "16")

        let lbToKg = try XCTUnwrap(CalculatorEngine.evaluate("1 lb in kg"))
        XCTAssertEqual(lbToKg.formattedValue, "0.45359237 kg")
        XCTAssertEqual(lbToKg.copyValue, "0.45359237")
    }

    func testDigitalStorageConversionsBase1024() throws {
        let tbToGb = try XCTUnwrap(CalculatorEngine.evaluate("1 tb to gb"))
        XCTAssertEqual(tbToGb.formattedValue, "1,024 GB")
        XCTAssertEqual(tbToGb.copyValue, "1024")

        let gbToMb = try XCTUnwrap(CalculatorEngine.evaluate("1 gb to mb"))
        XCTAssertEqual(gbToMb.formattedValue, "1,024 MB")
        XCTAssertEqual(gbToMb.copyValue, "1024")

        let mbToKb = try XCTUnwrap(CalculatorEngine.evaluate("1 mb in kb"))
        XCTAssertEqual(mbToKb.formattedValue, "1,024 KB")
        XCTAssertEqual(mbToKb.copyValue, "1024")

        let kbToB = try XCTUnwrap(CalculatorEngine.evaluate("1 kb -> b"))
        XCTAssertEqual(kbToB.formattedValue, "1,024 B")
        XCTAssertEqual(kbToB.copyValue, "1024")

        let reverse = try XCTUnwrap(CalculatorEngine.evaluate("2048 mb = gb"))
        XCTAssertEqual(reverse.formattedValue, "2 GB")
        XCTAssertEqual(reverse.copyValue, "2")
    }

    func testTemperatureConversions() throws {
        let cToF = try XCTUnwrap(CalculatorEngine.evaluate("100 c to f"))
        XCTAssertEqual(cToF.formattedValue, "212 °F")
        XCTAssertEqual(cToF.copyValue, "212")

        let fToC = try XCTUnwrap(CalculatorEngine.evaluate("32 f to c"))
        XCTAssertEqual(fToC.formattedValue, "0 °C")
        XCTAssertEqual(fToC.copyValue, "0")

        let chineseTemp = try XCTUnwrap(CalculatorEngine.evaluate("25摄氏度 to 华氏度"))
        XCTAssertEqual(chineseTemp.formattedValue, "77 °F")
        XCTAssertEqual(chineseTemp.copyValue, "77")

        let cToK = try XCTUnwrap(CalculatorEngine.evaluate("0 celsius to kelvin"))
        XCTAssertEqual(cToK.formattedValue, "273.15 K")
        XCTAssertEqual(cToK.copyValue, "273.15")

        let kToC = try XCTUnwrap(CalculatorEngine.evaluate("273.15 k in c"))
        XCTAssertEqual(kToC.formattedValue, "0 °C")
        XCTAssertEqual(kToC.copyValue, "0")

        let negForty = try XCTUnwrap(CalculatorEngine.evaluate("-40 c -> f"))
        XCTAssertEqual(negForty.formattedValue, "-40 °F")
        XCTAssertEqual(negForty.copyValue, "-40")
    }

    func testDurationConversions() throws {
        let dToH = try XCTUnwrap(CalculatorEngine.evaluate("2 days to hours"))
        XCTAssertEqual(dToH.formattedValue, "48 h")
        XCTAssertEqual(dToH.copyValue, "48")

        let hToMin = try XCTUnwrap(CalculatorEngine.evaluate("2.5 hr to min"))
        XCTAssertEqual(hToMin.formattedValue, "150 min")
        XCTAssertEqual(hToMin.copyValue, "150")

        let dToS = try XCTUnwrap(CalculatorEngine.evaluate("1 d to s"))
        XCTAssertEqual(dToS.formattedValue, "86,400 s")
        XCTAssertEqual(dToS.copyValue, "86400")

        let msToS = try XCTUnwrap(CalculatorEngine.evaluate("500 ms to sec"))
        XCTAssertEqual(msToS.formattedValue, "0.5 s")
        XCTAssertEqual(msToS.copyValue, "0.5")

        let exprLhs = try XCTUnwrap(CalculatorEngine.evaluate("(10 + 5) km to m"))
        XCTAssertEqual(exprLhs.formattedValue, "15,000 m")
        XCTAssertEqual(exprLhs.copyValue, "15000")
    }

    // MARK: - Unix Timestamps

    func testUnixTimestampsSecondsAndMilliseconds() throws {
        // 1704067200 = 2024-01-01 00:00:00 UTC
        let sec = try XCTUnwrap(CalculatorEngine.evaluate("1704067200"))
        XCTAssertEqual(sec.categoryBadge, "时间戳")
        XCTAssertEqual(sec.copyValue, "2024-01-01T00:00:00Z")
        XCTAssertTrue(sec.subtitle.contains("UTC 2024-01-01 00:00:00"))

        let expectedLocalFormatter = DateFormatter()
        expectedLocalFormatter.locale = Locale(identifier: "en_US_POSIX")
        expectedLocalFormatter.timeZone = TimeZone.current
        expectedLocalFormatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let expectedLocal = expectedLocalFormatter.string(from: Date(timeIntervalSince1970: 1_704_067_200))
        XCTAssertEqual(sec.formattedValue, expectedLocal)

        // 13-digit milliseconds (exact second)
        let msExact = try XCTUnwrap(CalculatorEngine.evaluate("1704067200000"))
        XCTAssertEqual(msExact.categoryBadge, "时间戳")
        XCTAssertEqual(msExact.copyValue, "2024-01-01T00:00:00Z")
        XCTAssertEqual(msExact.formattedValue, expectedLocal)

        // 13-digit milliseconds with fractional subsecond
        let msFrac = try XCTUnwrap(CalculatorEngine.evaluate("1704067200500"))
        XCTAssertEqual(msFrac.copyValue, "2024-01-01T00:00:00.500Z")
        XCTAssertTrue(msFrac.subtitle.contains("UTC 2024-01-01 00:00:00.500"))

        // Range boundary checks
        XCTAssertNotNil(CalculatorEngine.evaluate("1000000000"))
        XCTAssertNotNil(CalculatorEngine.evaluate("4102444800"))
        XCTAssertNotNil(CalculatorEngine.evaluate("1000000000000"))
        XCTAssertNotNil(CalculatorEngine.evaluate("4102444800000"))
    }

    // MARK: - Timezones & Relative Dates

    func testTimezoneQueries() throws {
        // fixedNow = 2026-06-15 12:00:00 UTC
        let tokyo = try XCTUnwrap(CalculatorEngine.evaluate("now in tokyo", now: fixedNow))
        XCTAssertEqual(tokyo.formattedValue, "2026-06-15 21:00")
        XCTAssertEqual(tokyo.copyValue, "2026-06-15 21:00:00")
        XCTAssertEqual(tokyo.categoryBadge, "时区")
        XCTAssertTrue(tokyo.subtitle.contains("Asia/Tokyo"))

        let london = try XCTUnwrap(CalculatorEngine.evaluate("now in london", now: fixedNow))
        XCTAssertEqual(london.formattedValue, "2026-06-15 13:00") // BST (UTC+1) in June

        let nyc = try XCTUnwrap(CalculatorEngine.evaluate("now in nyc", now: fixedNow))
        XCTAssertEqual(nyc.formattedValue, "2026-06-15 08:00") // EDT (UTC-4) in June

        let newYork = try XCTUnwrap(CalculatorEngine.evaluate("now in new york", now: fixedNow))
        XCTAssertEqual(newYork.formattedValue, "2026-06-15 08:00")

        let sf = try XCTUnwrap(CalculatorEngine.evaluate("now in sf", now: fixedNow))
        XCTAssertEqual(sf.formattedValue, "2026-06-15 05:00") // PDT (UTC-7) in June

        let sanFrancisco = try XCTUnwrap(CalculatorEngine.evaluate("now in san francisco", now: fixedNow))
        XCTAssertEqual(sanFrancisco.formattedValue, "2026-06-15 05:00")

        let utc = try XCTUnwrap(CalculatorEngine.evaluate("now in utc", now: fixedNow))
        XCTAssertEqual(utc.formattedValue, "2026-06-15 12:00")

        let beijing = try XCTUnwrap(CalculatorEngine.evaluate("now in beijing", now: fixedNow))
        XCTAssertEqual(beijing.formattedValue, "2026-06-15 20:00")

        let shanghai = try XCTUnwrap(CalculatorEngine.evaluate("now in shanghai", now: fixedNow))
        XCTAssertEqual(shanghai.formattedValue, "2026-06-15 20:00")

        let paris = try XCTUnwrap(CalculatorEngine.evaluate("now in paris", now: fixedNow))
        XCTAssertEqual(paris.formattedValue, "2026-06-15 14:00") // CEST (UTC+2) in June

        let berlin = try XCTUnwrap(CalculatorEngine.evaluate("now in berlin", now: fixedNow))
        XCTAssertEqual(berlin.formattedValue, "2026-06-15 14:00")

        let singapore = try XCTUnwrap(CalculatorEngine.evaluate("now in singapore", now: fixedNow))
        XCTAssertEqual(singapore.formattedValue, "2026-06-15 20:00")

        let seoul = try XCTUnwrap(CalculatorEngine.evaluate("now in seoul", now: fixedNow))
        XCTAssertEqual(seoul.formattedValue, "2026-06-15 21:00")
    }

    func testRelativeDateArithmetic() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current

        let dateTimeFmt = DateFormatter()
        dateTimeFmt.locale = Locale(identifier: "en_US_POSIX")
        dateTimeFmt.timeZone = TimeZone.current
        dateTimeFmt.dateFormat = "yyyy-MM-dd HH:mm"

        let dateOnlyFmt = DateFormatter()
        dateOnlyFmt.locale = Locale(identifier: "en_US_POSIX")
        dateOnlyFmt.timeZone = TimeZone.current
        dateOnlyFmt.dateFormat = "yyyy-MM-dd"

        // now + 14d
        let plus14d = try XCTUnwrap(CalculatorEngine.evaluate("now + 14d", now: fixedNow))
        let expected14d = try XCTUnwrap(calendar.date(byAdding: .day, value: 14, to: fixedNow))
        XCTAssertEqual(plus14d.formattedValue, dateTimeFmt.string(from: expected14d))
        XCTAssertEqual(plus14d.copyValue, dateTimeFmt.string(from: expected14d))
        XCTAssertEqual(plus14d.categoryBadge, "日期")

        // today + 3w
        let plus3w = try XCTUnwrap(CalculatorEngine.evaluate("today + 3w", now: fixedNow))
        let expected3w = try XCTUnwrap(calendar.date(byAdding: .day, value: 21, to: fixedNow))
        XCTAssertEqual(plus3w.formattedValue, dateOnlyFmt.string(from: expected3w))
        XCTAssertEqual(plus3w.copyValue, dateOnlyFmt.string(from: expected3w))

        // now - 6h
        let minus6h = try XCTUnwrap(CalculatorEngine.evaluate("now - 6h", now: fixedNow))
        let expectedMinus6h = try XCTUnwrap(calendar.date(byAdding: .hour, value: -6, to: fixedNow))
        XCTAssertEqual(minus6h.formattedValue, dateTimeFmt.string(from: expectedMinus6h))
        XCTAssertEqual(minus6h.copyValue, dateTimeFmt.string(from: expectedMinus6h))

        // today - 2d
        let minus2d = try XCTUnwrap(CalculatorEngine.evaluate("today - 2d", now: fixedNow))
        let expectedMinus2d = try XCTUnwrap(calendar.date(byAdding: .day, value: -2, to: fixedNow))
        XCTAssertEqual(minus2d.formattedValue, dateOnlyFmt.string(from: expectedMinus2d))
        XCTAssertEqual(minus2d.copyValue, dateOnlyFmt.string(from: expectedMinus2d))

        // Chained offset: now + 1d + 2h
        let chained = try XCTUnwrap(CalculatorEngine.evaluate("now + 1d + 2h", now: fixedNow))
        let step1 = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: fixedNow))
        let step2 = try XCTUnwrap(calendar.date(byAdding: .hour, value: 2, to: step1))
        XCTAssertEqual(chained.formattedValue, dateTimeFmt.string(from: step2))
    }

    func testEdgeCasesFormattingAndImplicitMultiplication() throws {
        // Negative zero normalization
        let negZero = try XCTUnwrap(CalculatorEngine.evaluate("round(-0.1)"))
        XCTAssertEqual(negZero.formattedValue, "0")
        XCTAssertEqual(negZero.copyValue, "0")

        // Very large and very small numbers use clean scientific notation
        let huge = try XCTUnwrap(CalculatorEngine.evaluate("10 ^ 20"))
        XCTAssertEqual(huge.copyValue, "1e+20")

        let tiny = try XCTUnwrap(CalculatorEngine.evaluate("1 / 1000000000000"))
        XCTAssertEqual(tiny.copyValue, "1e-12")

        // Implicit multiplication
        let implicit1 = try XCTUnwrap(CalculatorEngine.evaluate("2(3 + 4)"))
        XCTAssertEqual(implicit1.copyValue, "14")

        let implicit2 = try XCTUnwrap(CalculatorEngine.evaluate("(2 + 3)(4 + 5)"))
        XCTAssertEqual(implicit2.copyValue, "45")

        let implicit3 = try XCTUnwrap(CalculatorEngine.evaluate("3sqrt(4)"))
        XCTAssertEqual(implicit3.copyValue, "6")

        // Mixed-case & whitespace-normalized timezone + IANA identifier + Chinese city name
        let nyUpper = try XCTUnwrap(CalculatorEngine.evaluate("  NOW   IN   New   York  ", now: fixedNow))
        XCTAssertEqual(nyUpper.formattedValue, "2026-06-15 08:00")

        let tokyoZh = try XCTUnwrap(CalculatorEngine.evaluate("now in 东京", now: fixedNow))
        XCTAssertEqual(tokyoZh.formattedValue, "2026-06-15 21:00")

        let iana = try XCTUnwrap(CalculatorEngine.evaluate("now in Asia/Tokyo", now: fixedNow))
        XCTAssertEqual(iana.formattedValue, "2026-06-15 21:00")

        // Equatable conformance
        XCTAssertEqual(
            CalculatorEngine.evaluate("1 + 2"),
            CalculatorEngine.evaluate("1 + 2")
        )
    }
}
