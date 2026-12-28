// Edit this in AboutWindow, not here. Version 1.1.0, pictures 4ee405b5d05fbb41a2b1285ba117a809af9a0dd17184a97aaf8eb92176622811, checksum 9771a729e6838c290075ebdcf19263ee0414cd9e7a1045dde558dd8c17412264
import Foundation

public extension AboutBanner {
    /// The Leaf Company. banner, for light and dark mode. Opens leaf.industries.
    static let leafCompany = AboutBanner("Leaf Company", picture: .shared("AboutLeafLight", dark: "AboutLeafDark"),
                                         url: URL(string: "https://www.leaf.industries")!)
}
