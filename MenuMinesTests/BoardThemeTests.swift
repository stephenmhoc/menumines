import SwiftUI
import Testing
@testable import MenuMines

@Suite("Board Theme Tests")
struct BoardThemeTests {
    private static let appearances = [(false, false), (true, false), (false, true), (true, true)]

    @Test("A missing or unknown stored theme is Classic")
    func testStoredValueFallsBackToClassic() {
        #expect(BoardTheme(storedValue: nil) == .classic)
        #expect(BoardTheme(storedValue: "neon-from-the-future") == .classic)
        for theme in BoardTheme.allCases {
            #expect(BoardTheme(storedValue: theme.rawValue) == theme)
        }
    }

    @Test("Stored names don't change, since they're in players' settings")
    func testRawValuesAreStable() {
        #expect(BoardTheme.allCases.map(\.rawValue) == ["classic", "retro", "forest", "midnight"])
        #expect(Constants.SettingsKeys.boardTheme == "com.menumines.boardTheme")
    }

    @Test("Every theme has eight different number colours in every appearance")
    func testNumberColoursAreDistinct() {
        for theme in BoardTheme.allCases {
            for (isDark, isIncreased) in Self.appearances {
                let palette = theme.palette(isDark: isDark, isIncreasedContrast: isIncreased)
                #expect(palette.numbers.count == 8, "\(theme)")
                #expect(Set(palette.numbers).count == 8, "\(theme) repeats a number colour")
                #expect(palette.revealedFill != palette.coveredTop, "\(theme): opened and covered tiles match")
            }
        }
    }

    private struct Tone {
        let lab: [Double]
        let luminance: Double

        /// A color drawn over another at some opacity, blended as the screen does.
        init(_ color: Color, opacity: Double, over background: Color) {
            let top = color.resolve(in: EnvironmentValues()), bottom = background.resolve(in: EnvironmentValues())
            func blend(_ part: KeyPath<Color.Resolved, Float>) -> Double {
                Double(top[keyPath: part]) * opacity + Double(bottom[keyPath: part]) * (1 - opacity)
            }
            self.init(Color(red: blend(\.red), green: blend(\.green), blue: blend(\.blue)))
        }

        init(_ color: Color) {
            let resolved = color.resolve(in: EnvironmentValues())
            let (r, g, b) = (Double(resolved.linearRed), Double(resolved.linearGreen), Double(resolved.linearBlue))
            luminance = 0.2126 * r + 0.7152 * g + 0.0722 * b
            let l = cbrt(0.41222 * r + 0.53633 * g + 0.05145 * b)
            let m = cbrt(0.21190 * r + 0.68070 * g + 0.10740 * b)
            let s = cbrt(0.08830 * r + 0.28172 * g + 0.62998 * b)
            lab = [
                0.21045 * l + 0.79362 * m - 0.00407 * s,
                1.97800 * l - 2.42859 * m + 0.45059 * s,
                0.02590 * l + 0.78277 * m - 0.80868 * s
            ]
        }

        func distance(to other: Tone) -> Double {
            zip(lab, other.lab).map { ($0 - $1) * ($0 - $1) }.reduce(0, +).squareRoot()
        }

        func contrast(with other: Tone) -> Double {
            (max(luminance, other.luminance) + 0.05) / (min(luminance, other.luminance) + 0.05)
        }
    }

    @Test("Region colors can be told apart, and what's drawn on them can be seen")
    func testRegionColoursAreLegible() {
        for theme in BoardTheme.allCases {
            for (isDark, isIncreased) in Self.appearances {
                let palette = theme.palette(isDark: isDark, isIncreasedContrast: isIncreased)
                let tones = palette.regions.map { Tone($0) }
                for region in palette.regions {
                    func contrast(atOpacity opacity: Double) -> Double {
                        Tone(palette.regionInk, opacity: opacity, over: region).contrast(with: Tone(region))
                    }
                    let own = contrast(atOpacity: BeaconMarkOpacity.ruledOut(isIncreasedContrast: isIncreased))
                    let automatic = contrast(
                        atOpacity: BeaconMarkOpacity.ruledOutByBeacon(isIncreasedContrast: isIncreased)
                    )
                    #expect(own >= 3, "\(theme), dark: \(isDark)")
                    #expect(automatic >= (isIncreased ? 3 : 2.2), "\(theme), dark: \(isDark)")
                }
                for (index, tone) in tones.enumerated() {
                    for other in tones[(index + 1)...] {
                        #expect(tone.distance(to: other) > 0.12, "\(theme), dark: \(isDark)")
                    }
                    #expect(tone.contrast(with: Tone(palette.regionInk)) >= 4.4, "\(theme), dark: \(isDark)")
                    #expect(tone.contrast(with: Tone(palette.regionLitInk)) >= 2.9, "\(theme), dark: \(isDark)")
                }
            }
        }
    }

    @Test("Every theme has a color for each region")
    func testRegionColoursAreDistinct() {
        for theme in BoardTheme.allCases {
            for (isDark, isIncreased) in Self.appearances {
                let palette = theme.palette(isDark: isDark, isIncreasedContrast: isIncreased)
                #expect(Set(palette.regions).count == BeaconsPuzzle.size, "\(theme)")
                #expect(palette.region(-1) == palette.regions[0] && palette.region(20) == palette.regions[8])
            }
        }
    }

    @Test("Counts outside one to eight take the nearest colour")
    func testNumberLookupIsClamped() {
        let palette = BoardTheme.classic.palette(isDark: false, isIncreasedContrast: false)
        #expect(palette.number(0) == palette.numbers[0])
        #expect(palette.number(9) == palette.numbers[7])
        #expect(palette.number(3) == palette.numbers[2])
    }

    @Test("Every theme has an English name")
    func testThemeTitles() {
        let titles = BoardTheme.allCases.map(\.title)
        #expect(titles == ["Classic", "Retro", "Forest", "Midnight"])
    }
}
