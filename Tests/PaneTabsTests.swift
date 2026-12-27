@main
struct PaneTabsTests {
    static func main() {
        let folded = OrderedTabLayout.resolve(width: 466, height: 678, regularWidth: false, verticalBar: true)
        let portrait = OrderedTabLayout.resolve(width: 669, height: 951, regularWidth: true, verticalBar: false)
        let landscape = OrderedTabLayout.resolve(width: 951, height: 669, regularWidth: true, verticalBar: true)
        let phone = OrderedTabLayout.resolve(width: 402, height: 874, regularWidth: false, verticalBar: false)
        precondition(folded == .singleSide && folded.items == TabBarItem.bottomTabs)
        precondition(portrait == .bottom && portrait.items == TabBarItem.bottomTabs)
        precondition(landscape == .dual && landscape.items == TabBarItem.rightTabs)
        precondition(phone == .bottom)
        precondition(OrderedTabLayout.resolve(width: 678, height: 466, regularWidth: false, verticalBar: true) == .singleSide)
        var tabs = PaneTabs()
        precondition(tabs.current == .quick && tabs.right == .view)
        precondition(TabBarItem.rightTabs == [.view, .library, .statistic, .setting])
        precondition(TabBarItem.bottomTabs == [.quick, .view, .library, .statistic, .setting])
        for right in TabBarItem.rightTabs {
            for compact in TabBarItem.bottomTabs {
                tabs.current = right
                precondition(tabs.right == right && tabs.current == right)
                tabs.current = compact
                precondition(tabs.current == compact)
                precondition(tabs.right == (compact == .quick ? right : compact))
            }
        }
        print("PASS: folded and unfolded Duo, regular phone, tab lists and selection across folding")
    }
}
