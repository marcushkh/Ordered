//
//  TabBar.swift
//  Ordered
//
//  Created by Kai Hin Hung on 29/7/2024.
//

import SwiftUI

struct TabBar: View {
    @ObservedObject var viewModel: ContentViewModel
    var layout: OrderedTabLayout = .bottom
    private var isSideBar: Bool { layout != .bottom }

    static func sideBarSize(for layout: OrderedTabLayout) -> CGSize {
        let count = CGFloat(layout.items.count)
        // Include the capsule padding and the outside margins.
        return CGSize(width: 44 + 8 + 10, height: count * 44 + (count - 1) * 6 + 8 + 12)
    }

    private var selectedTab: TabBarItem {
        layout == .dual ? viewModel.tabs.right : viewModel.currentTab
    }
    
    var body: some View {
        if !isSideBar {
            styledBar
                .padding(.horizontal, K.horizontal_padding)
                .ignoresSafeArea()
        } else {
            styledBar
                .padding(.horizontal, 5)
                .padding(.bottom, 12)
        }
    }

    private var styledBar: some View {
        Group {
            if #available(iOS 26.0, *) {
                tabItems
                    .glassEffect(
                        .regular
                            .tint(Color.color1.opacity(0.35))
                            .interactive(),
                        in: Capsule()
                    )
            } else {
                tabItems
                    .background(Color.color1.opacity(0.9), in: Capsule())
            }
        }
    }

    private var tabItems: some View {
        let stack = !isSideBar
            ? AnyLayout(HStackLayout(spacing: 0))
            : AnyLayout(VStackLayout(spacing: 6))
        return stack {
            ForEach(layout.items) { item in
                let tabBarIcon = Image(systemName: selectedTab == item ? item.selectedIcon : item.icon)
                    .resizable()
                    .scaledToFit()
                    .frame(width: K.small_size, height: K.small_size)
                    .symbolEffect(.bounce, value: selectedTab == item)

                Button {
                    guard selectedTab != item else { return }
                    HapticFeedback.light()
                    viewModel.currentTab = item
                    viewModel.tutorial.openedTab(item.rawValue)
                } label: {
                    VStack(spacing: 4) {
                        tabBarIcon
                    }
                    .foregroundStyle(selectedTab == item ? Color.color3 : Color.primary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                    .padding(.horizontal, !isSideBar ? 4 : 0)
                }
                .showCase(.completedTab, enabled: item == .view)
                .showCase(.libraryTab, enabled: item == .library)
                .showCase(.statisticsTab, enabled: item == .statistic)
                .accessibilityLabel(layout == .dual ? "Right pane, \(item.label)" : item.label)
                .accessibilityAddTraits(selectedTab == item ? .isSelected : [])
                .buttonStyle(.plain)
                .frame(width: !isSideBar ? nil : 44)
                .frame(maxWidth: !isSideBar ? .infinity : nil)
            }
        }
        .padding(4)
        .contentShape(Capsule())
    }
}


enum TabBarItem: String, CaseIterable, Identifiable {
    case view
    case quick
    case library
    case statistic
    case setting
    
    static let rightTabs: [Self] = [.view, .library, .statistic, .setting]
    static let bottomTabs: [Self] = [.quick] + rightTabs

    var id: String { self.rawValue }
    
    var icon: String {
        switch self {
        
        case .view:
            return "list.triangle"
        case .quick:
            return "house"
        case .library:
            return "books.vertical"
        case .statistic:
            return "chart.bar"
        case .setting:
            return "gearshape"
        }
    }

    var selectedIcon: String {
        switch self {
        case .view:
            return "list.triangle"
        case .quick:
            return "house.fill"
        case .library:
            return "books.vertical.fill"
        case .statistic:
            return "chart.bar.fill"
        case .setting:
            return "gearshape.fill"
        }
    }
    
    var label: String {
        switch self {
        case .view:
            return "View"
        case .quick:
            return "Home"
        case .library:
            return "Library"
        case .statistic:
            return "Statistic"
        case .setting:
            return "Setting"
        }
    }
}

struct PaneTabs {
    // Choosing Home on a compact screen preserves the last companion tab.
    private(set) var right: TabBarItem = .view
    var current: TabBarItem = .quick {
        didSet {
            if current != .quick { right = current }
        }
    }
}

enum OrderedTabLayout {
    case bottom, singleSide, dual

    var items: [TabBarItem] {
        self == .dual ? TabBarItem.rightTabs : TabBarItem.bottomTabs
    }

    static func resolve(width: Double, height: Double, regularWidth: Bool, verticalBar: Bool) -> Self {
        if regularWidth && width >= 600 && width > height { return .dual }
        return verticalBar ? .singleSide : .bottom
    }
}
