import Foundation

// Proof driver for the offline city database.
//
// Data source for the committed resource: GeoNames, https://www.geonames.org,
// CC BY 4.0, https://creativecommons.org/licenses/by/4.0/
//
// Run with:  ./scripts/prove.sh scripts/prove/cities.swift
//
// prove.sh concatenates the SunlitCore sources and compiles them with swiftc,
// so there is no bundle here and nothing to load a resource from. The synthetic
// half of this driver therefore writes the version 1 blob itself, in memory,
// and feeds it through the same `CityIndex(data:)` the app uses. The real half
// reads the committed file by absolute path when it is on disk, which is what
// catches a drift between the Python folding in build.py and the Swift folding
// in CityIndex.swift. Neither half alone would.

var failures = 0

func fail(_ message: String) {
    print("FAIL  \(message)")
    failures += 1
}

func checkTrue(_ label: String, _ condition: Bool) {
    if !condition { fail(label) }
}

func checkEqual<T: Equatable>(_ label: String, _ got: T, _ want: T) {
    if got != want { fail("\(label): got \(got), want \(want)") }
}

func check(_ label: String, _ got: Double, _ want: Double, _ tolerance: Double) {
    let delta = abs(got - want)
    if delta > tolerance {
        fail("\(label): got \(got), want \(want), off by \(delta)")
    }
}

// MARK: A synthetic database, written in the format CityIndex reads

struct SyntheticCity {
    let name: String
    let asciiName: String
    let countryCode: String
    let latitude: Double
    let longitude: Double
    let elevation: Int
    let population: Int
    let timeZone: String
}

func appendLittleEndian(_ bytes: inout [UInt8], _ value: UInt32) {
    bytes.append(UInt8(value & 0xFF))
    bytes.append(UInt8((value >> 8) & 0xFF))
    bytes.append(UInt8((value >> 16) & 0xFF))
    bytes.append(UInt8((value >> 24) & 0xFF))
}

func appendLittleEndian(_ bytes: inout [UInt8], _ value: UInt16) {
    bytes.append(UInt8(value & 0xFF))
    bytes.append(UInt8((value >> 8) & 0xFF))
}

/// Encode cities into the version 1 blob, mirroring build.py.
func encodeSynthetic(_ cities: [SyntheticCity]) -> Data {
    // Population descending, name ascending inside a tie, exactly as the
    // script sorts, because search ranking rides on that storage order.
    let ordered = cities.sorted {
        $0.population == $1.population ? $0.name < $1.name : $0.population > $1.population
    }
    let zones = Array(Set(cities.map { $0.timeZone })).sorted()
    var zoneIndex: [String: UInt16] = [:]
    for (position, zone) in zones.enumerated() { zoneIndex[zone] = UInt16(position) }

    var zoneTable: [UInt8] = []
    for zone in zones {
        let encoded = Array(zone.utf8)
        zoneTable.append(UInt8(encoded.count))
        zoneTable += encoded
    }

    var records: [UInt8] = []
    var nameBlob: [UInt8] = []
    var keyBlob: [UInt8] = []

    for city in ordered {
        let encodedName = Array(city.name.utf8)
        let nameOffset = UInt32(nameBlob.count)
        nameBlob += encodedName

        var keys: [String] = []
        for candidate in [city.name, city.asciiName] {
            let key = CityIndex.foldedSearchKey(candidate)
            if !key.isEmpty && !keys.contains(key) { keys.append(key) }
        }
        for (position, key) in keys.enumerated() {
            let encoded = Array(key.utf8)
            let marker: UInt8 = position == keys.count - 1 ? 0x80 : 0x00
            keyBlob.append(UInt8(encoded.count) | marker)
            keyBlob += encoded
        }

        appendLittleEndian(&records, UInt32(bitPattern: Int32(city.latitude * 1e5)))
        appendLittleEndian(&records, UInt32(bitPattern: Int32(city.longitude * 1e5)))
        appendLittleEndian(&records, UInt32(city.population))
        appendLittleEndian(&records, UInt16(bitPattern: Int16(city.elevation)))
        appendLittleEndian(&records, zoneIndex[city.timeZone]!)
        let country = Array(city.countryCode.utf8)
        records.append(country.count > 0 ? country[0] : 0x20)
        records.append(country.count > 1 ? country[1] : 0x20)
        appendLittleEndian(&records, nameOffset)
        records.append(UInt8(encodedName.count))
        records.append(0)
    }

    let headerSize = 48
    let zoneOffset = headerSize
    let recordOffset = zoneOffset + zoneTable.count
    let nameOffset = recordOffset + records.count
    let keyOffset = nameOffset + nameBlob.count

    var header: [UInt8] = Array("SUNCITY1".utf8)
    appendLittleEndian(&header, UInt32(1))
    appendLittleEndian(&header, UInt32(ordered.count))
    appendLittleEndian(&header, UInt32(zones.count))
    appendLittleEndian(&header, UInt32(zoneOffset))
    appendLittleEndian(&header, UInt32(recordOffset))
    appendLittleEndian(&header, UInt32(nameOffset))
    appendLittleEndian(&header, UInt32(nameBlob.count))
    appendLittleEndian(&header, UInt32(keyOffset))
    appendLittleEndian(&header, UInt32(keyBlob.count))
    appendLittleEndian(&header, UInt32(0))
    precondition(header.count == headerSize, "synthetic header size drifted")

    return Data(header + zoneTable + records + nameBlob + keyBlob)
}

// MARK: Folding

// The query is folded on the device and the keys were folded by build.py. If
// these two ever disagree the search silently stops finding accented names, so
// the algorithm is pinned case by case here and again against the real file
// further down.
checkEqual("fold Koeln", CityIndex.foldedSearchKey("Köln"), "koln")
checkEqual("fold KOELN uppercase", CityIndex.foldedSearchKey("KÖLN"), "koln")
checkEqual("fold Sao Paulo", CityIndex.foldedSearchKey("São Paulo"), "sao paulo")
checkEqual("fold Zurich", CityIndex.foldedSearchKey("Zürich"), "zurich")
// An apostrophe and a full stop vanish, so the same place typed either way
// folds to one key.
checkEqual("fold Saint John's", CityIndex.foldedSearchKey("St. John's"), "st johns")
checkEqual("fold saint johns plain", CityIndex.foldedSearchKey("st johns"), "st johns")
// A hyphen becomes a space, so does a typed space.
checkEqual("fold Baden-Baden", CityIndex.foldedSearchKey("Baden-Baden"), "baden baden")
checkEqual("fold baden baden", CityIndex.foldedSearchKey("baden baden"), "baden baden")
// Latin letters that Unicode decomposition does not touch.
checkEqual("fold Koge", CityIndex.foldedSearchKey("Køge"), "koge")
checkEqual("fold Lodz", CityIndex.foldedSearchKey("Łódź"), "lodz")
checkEqual("fold Aarhus ligature", CityIndex.foldedSearchKey("Ærø"), "aero")
checkEqual("fold sharp s", CityIndex.foldedSearchKey("Gießen"), "giessen")
checkEqual("fold dotted capital i", CityIndex.foldedSearchKey("İzmir"), "izmir")
checkEqual("fold whitespace collapse", CityIndex.foldedSearchKey("  New   York  "), "new york")
checkEqual("fold digits survive", CityIndex.foldedSearchKey("Bat Yam 3"), "bat yam 3")
// Japanese aliases are independent of the generated ASCII keys.
checkEqual("kanji has no ASCII key", CityIndex.foldedSearchKey("東京"), "")
checkEqual("fold punctuation only", CityIndex.foldedSearchKey("... '' ---"), "")

// MARK: Synthetic database

let synthetic: [SyntheticCity] = [
    SyntheticCity(name: "Köln", asciiName: "Koeln", countryCode: "DE",
                  latitude: 50.93333, longitude: 6.95, elevation: 58,
                  population: 1_024_621, timeZone: "Europe/Berlin"),
    SyntheticCity(name: "São Paulo", asciiName: "Sao Paulo", countryCode: "BR",
                  latitude: -23.5475, longitude: -46.63611, elevation: 769,
                  population: 12_400_232, timeZone: "America/Sao_Paulo"),
    SyntheticCity(name: "Springfield", asciiName: "Springfield", countryCode: "US",
                  latitude: 39.80172, longitude: -89.64371, elevation: 190,
                  population: 114_394, timeZone: "America/Chicago"),
    SyntheticCity(name: "Springdale", asciiName: "Springdale", countryCode: "US",
                  latitude: 36.18674, longitude: -94.12881, elevation: 383,
                  population: 84_161, timeZone: "America/Chicago"),
    SyntheticCity(name: "Palm Springs", asciiName: "Palm Springs", countryCode: "US",
                  latitude: 33.83030, longitude: -116.54529, elevation: 148,
                  population: 44_575, timeZone: "America/Los_Angeles"),
    SyntheticCity(name: "Ushuaia", asciiName: "Ushuaia", countryCode: "AR",
                  latitude: -54.80191, longitude: -68.30295, elevation: 33,
                  population: 63_685, timeZone: "America/Argentina/Ushuaia"),
    SyntheticCity(name: "Nuku'alofa", asciiName: "Nuku'alofa", countryCode: "TO",
                  latitude: -21.13938, longitude: -175.20180, elevation: 5,
                  population: 22_400, timeZone: "Pacific/Tongatapu"),
    SyntheticCity(name: "Apia", asciiName: "Apia", countryCode: "WS",
                  latitude: -13.83333, longitude: -171.76666, elevation: 2,
                  population: 40_407, timeZone: "Pacific/Apia"),
    SyntheticCity(name: "Longyearbyen", asciiName: "Longyearbyen", countryCode: "SJ",
                  latitude: 78.22334, longitude: 15.64689, elevation: 21,
                  population: 2_000, timeZone: "Arctic/Longyearbyen"),
    SyntheticCity(name: "New York City", asciiName: "New York City", countryCode: "US",
                  latitude: 40.71427, longitude: -74.00597, elevation: 10,
                  population: 8_804_190, timeZone: "America/New_York"),
    SyntheticCity(name: "York", asciiName: "York", countryCode: "GB",
                  latitude: 53.95763, longitude: -1.08271, elevation: 17,
                  population: 156_135, timeZone: "Europe/London"),
    // Two keys where the query is a substring of the first and a prefix of the
    // second, with a smaller city that matches as a prefix outright. This is the
    // shape that decides whether a city is classed by its best key or by its
    // first matching one; the real resource has eleven cities in it.
    SyntheticCity(name: "Donostia / San Sebastián", asciiName: "San Sebastian",
                  countryCode: "ES", latitude: 43.31283, longitude: -1.97499,
                  elevation: 12, population: 185_357, timeZone: "Europe/Madrid"),
    SyntheticCity(name: "San Sebastián de los Reyes", asciiName: "San Sebastian de los Reyes",
                  countryCode: "ES", latitude: 40.54746, longitude: -3.62612,
                  elevation: 700, population: 75_912, timeZone: "Europe/Madrid"),
]

guard let index = try? CityIndex(data: encodeSynthetic(synthetic)) else {
    print("FATAL  the synthetic blob did not load")
    exit(1)
}

checkEqual("synthetic count", index.count, synthetic.count)

// Storage order is population descending, and every search leans on that.
var previousPopulation = Int.max
for position in 0..<index.count {
    let city = index.city(at: position)
    if city.population > previousPopulation {
        fail("synthetic storage order broke at \(position) with \(city.name)")
        break
    }
    previousPopulation = city.population
}
checkEqual("synthetic most populous first", index.city(at: 0).name, "São Paulo")

// Every field survives the round trip, including the ones a fixed width record
// is easiest to get wrong: a negative coordinate, an elevation, a time zone.
let koeln = index.search("koeln", limit: 5)
checkEqual("koeln finds one city", koeln.count, 1)
if let city = koeln.first {
    checkEqual("koeln name", city.name, "Köln")
    checkEqual("koeln country", city.countryCode, "DE")
    check("koeln latitude", city.latitude, 50.93333, 1e-5)
    check("koeln longitude", city.longitude, 6.95, 1e-5)
    check("koeln elevation", city.elevation, 58, 1e-9)
    checkEqual("koeln population", city.population, 1_024_621)
    checkEqual("koeln time zone", city.timeZoneIdentifier, "Europe/Berlin")
}

let ushuaia = index.search("ushuaia", limit: 5)
if let city = ushuaia.first {
    check("ushuaia negative latitude", city.latitude, -54.80191, 1e-5)
    check("ushuaia negative longitude", city.longitude, -68.30295, 1e-5)
    checkEqual("ushuaia time zone", city.timeZoneIdentifier, "America/Argentina/Ushuaia")
} else {
    fail("ushuaia not found")
}

// Diacritic and case insensitivity, in both directions.
checkEqual("koln finds Koeln", index.search("koln", limit: 5).first?.name ?? "", "Köln")
checkEqual("KÖLN finds Koeln", index.search("KÖLN", limit: 5).first?.name ?? "", "Köln")
checkEqual("Köln finds Koeln", index.search("Köln", limit: 5).first?.name ?? "", "Köln")
checkEqual("sao finds Sao Paulo", index.search("sao", limit: 5).first?.name ?? "", "São Paulo")
checkEqual("SÃO PAULO finds Sao Paulo",
           index.search("SÃO PAULO", limit: 5).first?.name ?? "", "São Paulo")
// The apostrophe is deleted on both sides, so either spelling reaches it.
checkEqual("nukualofa without apostrophe",
           index.search("nukualofa", limit: 5).first?.name ?? "", "Nuku'alofa")
checkEqual("nuku'alofa with apostrophe",
           index.search("nuku'alofa", limit: 5).first?.name ?? "", "Nuku'alofa")

// A city with two keys must still appear once.
checkEqual("koln does not duplicate", index.search("ko", limit: 10).filter { $0.name == "Köln" }.count, 1)

// Ranking inside the prefix class is population descending, and the substring
// class follows the whole prefix class.
let springs = index.search("spring", limit: 10)
checkEqual("spring result count", springs.count, 3)
checkEqual("spring first", springs[0].name, "Springfield")     // prefix, 114,394
checkEqual("spring second", springs[1].name, "Springdale")     // prefix, 84,161
checkEqual("spring third", springs[2].name, "Palm Springs")    // substring, 44,575

// Prefix beats substring even when the substring match is far more populous.
// This is the case that a naive "sort every hit by population" would get wrong:
// York has 156,135 people and New York City has 8,804,190, and York still comes
// first, because the query starts its name.
let yorks = index.search("york", limit: 10)
checkEqual("york result count", yorks.count, 2)
checkEqual("york prefix class first", yorks[0].name, "York")
checkEqual("york substring class second", yorks[1].name, "New York City")
checkTrue("york first is the smaller city", yorks[0].population < yorks[1].population)
// Reading it the other way round: "field" only ever matches inside a name.
checkEqual("field substring", index.search("field", limit: 10).first?.name ?? "", "Springfield")

// A city is classed by the best of its keys. "san sebastian" sits inside the
// first key of Donostia / San Sebastián and starts its second, so it is a prefix
// hit and outranks the smaller town whose only key it also starts. Deciding on
// the first key that matched would put the larger city into the substring class
// and, with a short list, off the end of it.
let sebastians = index.search("san sebastian", limit: 10)
checkEqual("san sebastian result count", sebastians.count, 2)
checkEqual("san sebastian best key wins", sebastians[0].name, "Donostia / San Sebastián")
checkEqual("san sebastian runner up", sebastians[1].name, "San Sebastián de los Reyes")
checkEqual("san sebastian survives a one-row list",
           index.search("san sebastian", limit: 1).first?.name ?? "", "Donostia / San Sebastián")
// The other key still works on its own, and still only yields the city once.
checkEqual("donostia by its first key",
           index.search("donostia", limit: 10).first?.name ?? "", "Donostia / San Sebastián")
checkEqual("donostia appears once",
           index.search("donostia", limit: 10).count, 1)

// The limit is honoured and a query that folds to nothing returns nothing.
checkEqual("limit one", index.search("s", limit: 1).count, 1)
// A caller asking for everything gets everything.
let everything = index.search("a", limit: Int.max)
checkTrue("an unbounded limit still returns results", everything.count > 0)
checkEqual("an unbounded limit matches a generous one",
           everything.count, index.search("a", limit: 100).count)
checkEqual("limit zero", index.search("s", limit: 0).count, 0)
checkEqual("empty query", index.search("", limit: 10).count, 0)
checkEqual("blank query", index.search("   ", limit: 10).count, 0)
checkEqual("an alias cannot add an absent city", index.search("東京").count, 0)
checkEqual("no match", index.search("qzxwv", limit: 10).count, 0)

// Nearest, on the synthetic set. Longyearbyen is the only place above the
// Arctic Circle here, and the query sits a degree away from it.
checkEqual("nearest to Svalbard",
           index.nearest(latitude: 78.0, longitude: 16.0)?.name ?? "", "Longyearbyen")
// Across the antimeridian: a query at 179 degrees east must reach Apia at
// 171.77 degrees west, 9 degrees away the short way and 351 the long way.
checkEqual("nearest across the antimeridian",
           index.nearest(latitude: -13.85, longitude: 179.5)?.name ?? "", "Apia")

// MARK: The committed resource

// prove.sh runs the compiled driver from the repository root, so this is an
// absolute path built from the working directory rather than from #filePath,
// which would point into the temporary compile directory.
let resourcePath = FileManager.default.currentDirectoryPath
    + "/Sources/Sunlit/Resources/Cities/cities.bin"

if let blob = try? Data(contentsOf: URL(fileURLWithPath: resourcePath)) {
    // The bundle budget for this resource is 3 MB.
    checkTrue("resource is under 3 MB", blob.count < 3 * 1024 * 1024)

    guard let cities = try? CityIndex(data: blob) else {
        print("FATAL  \(resourcePath) did not load")
        exit(1)
    }
    checkTrue("resource holds at least 25000 cities", cities.count >= 25_000)

    // Storage order across the whole table, not just the first page of it.
    var previous = Int.max
    var orderBroken = false
    for position in 0..<cities.count {
        let population = cities.city(at: position).population
        if population > previous { orderBroken = true; break }
        previous = population
    }
    checkTrue("resource is sorted by population descending", !orderBroken)

    // These are the cases the task names. They also prove that the Python
    // folding in build.py and the Swift folding here agree, because the keys
    // were written by one and the query is folded by the other.
    let koln = cities.search("koln", limit: 5)
    checkEqual("resource koln first name", koln.first?.name ?? "", "Köln")
    checkEqual("resource koln first country", koln.first?.countryCode ?? "", "DE")
    checkEqual("resource koln time zone", koln.first?.timeZoneIdentifier ?? "", "Europe/Berlin")
    checkEqual("resource koeln first name",
               cities.search("koeln", limit: 5).first?.name ?? "", "Köln")
    checkEqual("resource Köln typed with the umlaut",
               cities.search("Köln", limit: 5).first?.name ?? "", "Köln")

    let sao = cities.search("sao", limit: 5)
    checkEqual("resource sao first name", sao.first?.name ?? "", "São Paulo")
    checkEqual("resource sao first country", sao.first?.countryCode ?? "", "BR")
    checkEqual("resource SAO PAULO uppercase",
               cities.search("SAO PAULO", limit: 5).first?.name ?? "", "São Paulo")
    checkEqual("resource Sao Paulo with the tilde",
               cities.search("São Paulo", limit: 5).first?.name ?? "", "São Paulo")

    // Zürich carries two keys, "zurich" from the name and "zuerich" from the
    // ASCII name, so all three spellings a German keyboard produces arrive at
    // the same city.
    let zurich = cities.search("zurich", limit: 5)
    checkEqual("resource zurich first name", zurich.first?.name ?? "", "Zürich")
    checkEqual("resource zurich first country", zurich.first?.countryCode ?? "", "CH")
    checkEqual("resource zurich time zone",
               zurich.first?.timeZoneIdentifier ?? "", "Europe/Zurich")
    checkEqual("resource zuerich spelled out",
               cities.search("zuerich", limit: 5).first?.name ?? "", "Zürich")
    checkEqual("resource Zürich typed with the umlaut",
               cities.search("Zürich", limit: 5).first?.name ?? "", "Zürich")

    // A city whose script the fold cannot represent at all is reached by the
    // ASCII name GeoNames carries for it. Without this the whole Japanese,
    // Chinese and Korean half of the database would be unreachable and no test
    // over European names would notice.
    checkEqual("resource tokyo", cities.search("tokyo", limit: 5).first?.name ?? "", "Tokyo")
    checkEqual("resource tokyo time zone",
               cities.search("tokyo", limit: 5).first?.timeZoneIdentifier ?? "", "Asia/Tokyo")
    checkEqual("resource osaka", cities.search("osaka", limit: 5).first?.name ?? "", "Osaka")
    checkEqual("resource kyoto", cities.search("kyoto", limit: 5).first?.name ?? "", "Kyoto")
    checkEqual("resource shanghai",
               cities.search("shanghai", limit: 5).first?.name ?? "", "Shanghai")
    checkEqual("resource shanghai country",
               cities.search("shanghai", limit: 5).first?.countryCode ?? "", "CN")
    checkEqual("resource beijing", cities.search("beijing", limit: 5).first?.name ?? "", "Beijing")
    // Xi'an is stored with a typographic apostrophe. The fold deletes it on both
    // sides, so the ASCII spelling with no apostrophe still reaches it.
    checkEqual("resource xian without the apostrophe",
               cities.search("xian", limit: 5).first?.name ?? "", "Xi’an")
    checkEqual("resource seoul", cities.search("seoul", limit: 5).first?.name ?? "", "Seoul")

    // The Japanese calculator's 21 labels in web/golden-hour.js must lead to
    // the same records, including for names shared by several countries.
    let japaneseCities = [
        ("東京", "Tokyo", "JP"), ("札幌", "Sapporo", "JP"), ("横浜", "Yokohama", "JP"),
        ("京都", "Kyoto", "JP"), ("大阪", "Osaka", "JP"), ("那覇", "Naha", "JP"),
        ("オークランド", "Auckland", "NZ"), ("ベルリン", "Berlin", "DE"),
        ("ケープタウン", "Cape Town", "ZA"), ("シカゴ", "Chicago", "US"),
        ("ホノルル", "Honolulu", "US"), ("ロンドン", "London", "GB"),
        ("ロサンゼルス", "Los Angeles", "US"), ("ニューデリー", "New Delhi", "IN"),
        ("ニューヨーク", "New York City", "US"), ("パリ", "Paris", "FR"),
        ("サンフランシスコ", "San Francisco", "US"), ("シンガポール", "Singapore", "SG"),
        ("シドニー", "Sydney", "AU"), ("トロント", "Toronto", "CA"), ("トロムソ", "Tromsø", "NO")
    ]
    for (label, name, country) in japaneseCities {
        let matches = cities.search(label)
        checkEqual("Japanese label \(label)", matches.map(\.name), [name])
        checkEqual("same record for \(label)", matches.first,
                   cities.search(name).first { $0.name == name && $0.countryCode == country })
    }
    for (variant, name) in [
        ("　東京都 ", "Tokyo"), ("とうきょう", "Tokyo"), ("ｻｯﾎﾟﾛ", "Sapporo"),
        ("横浜市", "Yokohama"), ("京都市", "Kyoto"), ("おおさか", "Osaka"),
        ("那覇市", "Naha"), ("ｼﾄﾞﾆｰ", "Sydney"), ("サン・フランシスコ", "San Francisco"),
        ("ニューヨーク市", "New York City"), ("東京 Tokyo", "Tokyo")
    ] {
        checkEqual("variant \(variant)", cities.search(variant, limit: 1).first?.name ?? "", name)
    }
    checkEqual("Japanese prefix in population order", cities.search("ニュー").map(\.name),
               ["New York City", "New Delhi"])
    checkEqual("Japanese prefix with limit", cities.search("ニュー", limit: 1).map(\.name), ["New York City"])
    checkTrue("Japanese zero limit", cities.search("東京", limit: 0).isEmpty)
    for unknown in ["東京都市", "東京タワー", "パリパリ", "架空都市", "・　･", "☀️"] {
        checkTrue("no Japanese match for \(unknown)", cities.search(unknown).isEmpty)
    }

    // Ranking, measured rather than assumed: the results of a broad query come
    // back in population order.
    let broad = cities.search("san", limit: 20)
    checkEqual("resource broad query fills the limit", broad.count, 20)
    var rankBroken = false
    for position in 1..<broad.count where broad[position].population > broad[position - 1].population {
        rankBroken = true
    }
    checkTrue("resource ranks by population", !rankBroken)
    checkEqual("resource san first", broad.first?.name ?? "", "Santiago")

    // Prefix before substring, on the real data. York in England has 156,135
    // people, New York City has 8,804,190, and York is first because the query
    // starts its name. Every prefix match precedes the first substring match.
    let realYorks = cities.search("york", limit: 20)
    checkEqual("resource york first", realYorks.first?.name ?? "", "York")
    let newYorkPosition = realYorks.firstIndex { $0.name == "New York City" } ?? -1
    checkTrue("resource york reaches New York City", newYorkPosition > 0)
    if newYorkPosition > 0 {
        checkTrue("resource ranks prefix matches above a larger substring match",
                  realYorks[newYorkPosition - 1].population < realYorks[newYorkPosition].population)
    }

    // The class a two-key city lands in is decided by the best of its keys, not
    // by the first one that happens to match. GeoNames writes San Sebastián as
    // "Donostia / San Sebastián" with the ASCII name "San Sebastian", so the
    // query is a substring of the first key and a prefix of the second. Stopping
    // at the first match put the city, 185,357 people, into the substring class
    // behind San Sebastián de los Reyes at 75,912, San Sebastián de Mariquita at
    // 33,340, San Sebastián at 29,167 and San Sebastián el Grande at 28,138 —
    // and off the end of a five-row list entirely. Eleven cities in the
    // committed resource are in that shape.
    let sebastian = cities.search("san sebastian", limit: 25)
    checkEqual("resource san sebastian first", sebastian.first?.name ?? "",
               "Donostia / San Sebastián")
    checkTrue("resource san sebastian survives a short list",
              cities.search("san sebastian", limit: 5).first?.name == "Donostia / San Sebastián")
    checkTrue("resource san sebastian is the most populous of its hits",
              sebastian.allSatisfy { $0.population <= (sebastian.first?.population ?? 0) })

    // Elevation is carried, not dropped. Mexico City sits above 2200 m, and the
    // clear-sky UV and irradiance models read that elevation.
    if let mexico = cities.search("mexico city", limit: 3).first {
        checkEqual("resource Mexico City name", mexico.name, "Mexico City")
        checkTrue("resource carries elevation, Mexico City above 2000 m", mexico.elevation > 2000)
        checkEqual("resource Mexico City time zone", mexico.timeZoneIdentifier, "America/Mexico_City")
    } else {
        fail("resource did not find Mexico City")
    }

    // The Python folder and the Swift folder, checked against each other over
    // every name in the file rather than over a handful of chosen ones. Each
    // display name is folded here and has to come out equal to one of the keys
    // build.py wrote for that city. A single character on which the two
    // implementations disagreed — one Unicode category treated differently, one
    // letter missing from a transliteration table — would silently cost every
    // city spelled with it, and the fifteen hand-picked fold cases above would
    // not see it. 34,106 names, under a second.
    let raw = [UInt8](blob)
    func readWord(_ offset: Int) -> Int {
        Int(UInt32(raw[offset]) | (UInt32(raw[offset + 1]) << 8)
            | (UInt32(raw[offset + 2]) << 16) | (UInt32(raw[offset + 3]) << 24))
    }
    var storedKeys: [[String]] = Array(repeating: [], count: cities.count)
    var keyCursor = readWord(36)
    let keyFinish = keyCursor + readWord(40)
    var whichCity = 0
    while keyCursor < keyFinish && whichCity < cities.count {
        let header = raw[keyCursor]
        let length = Int(header & 0x7F)
        storedKeys[whichCity].append(
            String(decoding: raw[(keyCursor + 1)..<(keyCursor + 1 + length)], as: UTF8.self))
        if header & 0x80 != 0 { whichCity += 1 }
        keyCursor = keyCursor + 1 + length
    }
    checkEqual("the key blob walk lands on the city count", whichCity, cities.count)
    var foldMismatches = 0
    var firstMismatch = ""
    for position in 0..<cities.count {
        let folded = CityIndex.foldedSearchKey(cities.city(at: position).name)
        if !storedKeys[position].contains(folded) {
            foldMismatches += 1
            if firstMismatch.isEmpty {
                firstMismatch = "\(cities.city(at: position).name) folded to \(folded), "
                    + "build.py wrote \(storedKeys[position])"
            }
        }
    }
    checkEqual("Swift folding matches build.py on every name in the file, \(firstMismatch)",
               foldMismatches, 0)

    // Three known coordinates, one per hemisphere pairing.
    let nearMunich = cities.nearest(latitude: 48.1372, longitude: 11.5755)
    checkEqual("nearest to Munich centre", nearMunich?.name ?? "", "Munich")
    checkEqual("nearest to Munich country", nearMunich?.countryCode ?? "", "DE")

    let nearSydney = cities.nearest(latitude: -33.8688, longitude: 151.2093)
    checkEqual("nearest to Sydney harbour", nearSydney?.name ?? "", "Sydney")
    checkEqual("nearest to Sydney country", nearSydney?.countryCode ?? "", "AU")

    let nearNewYork = cities.nearest(latitude: 40.7128, longitude: -74.0060)
    checkEqual("nearest to Manhattan", nearNewYork?.name ?? "", "New York City")
    checkEqual("nearest to Manhattan country", nearNewYork?.countryCode ?? "", "US")

    // Timing. Search runs on every keystroke, so it has to finish inside a
    // frame.
    //
    // The query set matters more than the stopwatch does. An earlier version of
    // this driver timed "a", "e", "s", "an", "er", "new", "san" and "sao" and
    // described them as expensive because they "leave the prefix class short of
    // the limit". They do the opposite. Counted against the committed resource,
    // "a" has 2193 prefix matches, "s" has 3725, "e" has 778, "san" has 745:
    // eight of the sixteen fill the limit of 25 within the first few thousand
    // keys and leave the walk early. They measured 0.007 to 0.074 ms, the
    // cheapest queries in the set, and the driver was calling them the worst
    // case.
    //
    // A query is expensive when it (a) never fills the prefix class, so the walk
    // runs to the end of the key blob, and (b) begins with a byte that is common
    // in the blob, so the inner comparison is entered on many of its 313,904
    // bytes. 'a' occurs 45,956 times, 'n' 23,067, 'e' 22,792. The last six
    // entries below are that shape, "annaa" being an ordinary typing slip rather
    // than a contrivance. Measured side by side on one machine: worst of the old
    // set 0.390 ms on "koln", worst of the six added 0.696 ms on "a q", so the
    // set that was there understated the worst case by roughly a factor of two.
    let queries = ["a", "an", "ang", "ari", "berg", "e", "er", "eri", "ington",
                   "koln", "new", "s", "san", "sao", "ville", "zzzzz",
                   "aqx", "annaa", "aan", "a q", "nqz", "eqx", "東京", "ニュー", "しどにー"]
    var worstQuery = ""
    var worstMilliseconds = 0.0
    // Every result is counted into a sink that is asserted on below. Without it
    // the optimiser is free to delete the timed loop, and the driver would then
    // be reporting the cost of an empty for loop as proof of a fast search.
    var searchSink = 0
    for query in queries {
        // Each query is timed in five batches and the fastest batch is kept.
        // Search is a deterministic scan, so every millisecond above the
        // fastest batch belongs to something else that was running on the
        // machine. Taking a mean here would measure the build server's load
        // rather than this code.
        // Eleven batches rather than five, at half the rounds each, so the total
        // work is unchanged and the minimum has twice as many samples to be the
        // minimum of. On a loaded build machine the five-batch minimum for the
        // expensive queries wandered between 1.4 and 4.2 ms; this narrows it.
        var best = Double.infinity
        for _ in 0..<11 {
            let rounds = 10
            let started = ProcessInfo.processInfo.systemUptime
            for _ in 0..<rounds { searchSink += cities.search(query, limit: 25).count }
            let elapsed = (ProcessInfo.processInfo.systemUptime - started) / Double(rounds) * 1000.0
            if elapsed < best { best = elapsed }
        }
        if best > worstMilliseconds {
            worstMilliseconds = best
            worstQuery = query
        }
    }
    checkTrue("the timed searches actually ran", searchSink >= 100 * queries.count)
    print(String(format: "       search over %d cities, slowest of %d queries: %.3f ms on \"%@\"",
                 cities.count, queries.count, worstMilliseconds, worstQuery))
    // The frame budget is 16 ms, and that is the hard line.
    checkTrue("search stays inside the frame budget", worstMilliseconds < 16.0)
    // The second line is half a frame. The worst query measures 0.696 ms here,
    // so there is a factor of eleven in hand against the frame budget and a
    // factor of eleven again against this line. The line is not tighter because
    // the number it guards is a wall clock on a shared build machine: with the
    // old five-batch minimum the same query was seen at 4.2 ms during a load
    // spike, which the old 4 ms assertion would have failed. Tighten it if you
    // ever run this somewhere quiet.
    checkTrue("search is well inside the frame budget", worstMilliseconds < 8.0)

    var nearestSink = 0
    var nearestMilliseconds = Double.infinity
    for _ in 0..<5 {
        let startedNearest = ProcessInfo.processInfo.systemUptime
        for _ in 0..<20 {
            nearestSink += cities.nearest(latitude: 48.1372, longitude: 11.5755)?.population ?? 0
        }
        let elapsed = (ProcessInfo.processInfo.systemUptime - startedNearest) / 20.0 * 1000.0
        if elapsed < nearestMilliseconds { nearestMilliseconds = elapsed }
    }
    checkTrue("the timed nearest lookups actually ran", nearestSink > 0)
    print(String(format: "       nearest over %d cities: %.3f ms", cities.count, nearestMilliseconds))
    checkTrue("nearest stays inside the frame budget", nearestMilliseconds < 16.0)

    print(String(format: "       resource %d bytes, %d cities", blob.count, cities.count))
} else {
    // Not a pass. The generated file is committed precisely so that it is here.
    fail("the committed resource is missing at \(resourcePath)")
}

// MARK: Malformed input

// A truncated or foreign blob has to be rejected at load, because every read
// after that point trusts the header.
checkTrue("empty data is rejected", (try? CityIndex(data: Data())) == nil)
checkTrue("wrong magic is rejected",
          (try? CityIndex(data: Data(Array("NOTACITY".utf8) + [UInt8](repeating: 0, count: 64)))) == nil)
var wrongVersion = [UInt8](encodeSynthetic(synthetic))
wrongVersion[8] = 9
checkTrue("unsupported version is rejected", (try? CityIndex(data: Data(wrongVersion))) == nil)
let truncated = encodeSynthetic(synthetic).prefix(200)
checkTrue("truncated blob is rejected", (try? CityIndex(data: Data(truncated))) == nil)

if failures == 0 {
    print("cities: all checks passed")
} else {
    print("cities: \(failures) FAILURES")
    exit(1)
}
