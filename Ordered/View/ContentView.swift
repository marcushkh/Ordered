//
//  ContentView.swift
//  Ordered
//
//  Created by Kai Hin Hung on 9/7/2024.
//

import SwiftUI
import Combine
import CoreData
import RevenueCat
import RevenueCatUI

private extension EnvironmentValues {
    var prefersSideTabs: Bool {
        if #available(iOS 27.1, *) { return toolbarVerticalEdge != nil }
        return false
    }
}

struct ContentView: View {
    @Environment(\.prefersSideTabs) private var prefersSideTabs

    @Environment(\.managedObjectContext) private var viewContext
    @FetchRequest(
        sortDescriptors: [],
        predicate: NSPredicate(format: "isActive == true AND name == %@", "Morning")
    ) private var morningCategories: FetchedResults<Category>

    @StateObject var viewModel = ContentViewModel()
    @StateObject var dayPlannerVM = DayPlannerViewModel()
    @StateObject var statViewModel = StatViewModel()
    
    @AppStorage("welcomeScreen") var welcomeScreen: Bool = true
    
    @AppStorage("DayStartTime") private var dayStartTime = MyCalendar.defaultDayStartHour
    @AppStorage("FirstWeekday") private var firstWeekday = 0
    private let dayClock = Timer.publish(every: 30, on: .main, in: .common).autoconnect()

    @FocusState var searchTyping: Bool
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    
    var body: some View {
        GeometryReader{ geo in
            let w = geo.size.width
            let h = geo.size.height
            
            let insets = geo.safeAreaInsets
            let layout = OrderedTabLayout.resolve(
                width: w + insets.leading + insets.trailing,
                height: h + insets.top + insets.bottom,
                regularWidth: horizontalSizeClass == .regular,
                verticalBar: prefersSideTabs
            )

            Background(color: .cBackground, allFocusStates: [$searchTyping]){
                Group {
                    switch layout {
                    case .dual where !welcomeScreen && !viewModel.tutorial.isActive:
                        dualLayout(width: w, trailingInset: insets.trailing)
                    case .singleSide:
                        withSideBar(.singleSide, trailingInset: insets.trailing) {
                            singleLayout
                        }
                    default:
                        singleLayout
                            .environment(\.horizontalSizeClass, .compact)
                            .overlay(alignment: .bottom) {
                                if !searchTyping { TabBar(viewModel: viewModel).padding(.bottom, 10) }
                            }
                    }
                }
                .frame(width: w, height: h)
                .tutorialShowCase(viewModel)
                .overlay{
                    if welcomeScreen {
                        WelcomeScreen(viewModel: viewModel)
                            .background()
                    }
                }
                .sheet(isPresented: $viewModel.showChangeEvent){
                    ChangeEvent(viewModel: viewModel)
                }
                .onAppear {
                    refreshCurrentDay()
                    ReminderSyncService.shared.scheduleSync()
                    if !welcomeScreen { viewModel.startTutorialIfNeeded() }
                }
                .onChange(of: welcomeScreen) { _, isShowing in
                    if !isShowing { viewModel.startTutorialIfNeeded() }
                }
                .onChange(of: viewModel.tutorial.isActive) { wasActive, isActive in
                    if wasActive && !isActive {
                        viewModel.presentTutorialFollowUpIfNeeded()
                    }
                }
                .onReceive(dayClock) { _ in
                    refreshCurrentDay()
                    ReminderSyncService.shared.scheduleSync()
                }
                .onChange(of: dayStartTime) { _, _ in
                    refreshCurrentDay()
                    viewModel.viewedDate = MyCalendar.getToday()
                    statViewModel.returnToCurrentPeriod()
                }
                // when the app is re-entered set to current date
                .onChange(of: scenePhase, { oldValue, newValue in
                    if newValue == .active {
                        refreshCurrentDay()
                        ReminderSyncService.shared.scheduleSync()
                        Task { await viewModel.refreshSubscriptionStatus() }
                    }
                })
            }
            .sheet(isPresented: $viewModel.isShowPaywall) {
                PaywallView()
                    .onPurchaseCompleted { customerInfo in
                        viewModel.updateSubscription(customerInfo)
                        if viewModel.isSubscriptionActive { viewModel.isShowPaywall = false }
                    }
                    .onRestoreCompleted { customerInfo in
                        viewModel.updateSubscription(customerInfo)
                        if viewModel.isSubscriptionActive { viewModel.isShowPaywall = false }
                    }
            }
        }
        .environment(\.calendar, preferredCalendar)
        .task { await viewModel.observeSubscriptionUpdates() }
        .task { await viewModel.refreshSubscriptionStatus() }
        .alert("Couldn't Check Subscription", isPresented: Binding(
            get: { viewModel.subscriptionError != nil },
            set: { if !$0 { viewModel.subscriptionError = nil } }
        )) {
            Button("OK", role: .cancel) { viewModel.subscriptionError = nil }
        } message: {
            Text(viewModel.subscriptionError ?? "Please try again.")
        }
    }
    private var settingsInset: CGFloat {
        horizontalSizeClass == .regular ? 28 : 0
    }

    private var singleLayout: some View {
        VStack(spacing: 0) {
            header(for: viewModel.currentTab)
            // Keep the original tab container and its cached screens on compact displays.
            TabView(selection: $viewModel.currentTab) {
                screen(.quick).toolbar(.hidden, for: .tabBar).tag(TabBarItem.quick)
                screen(.view).toolbar(.hidden, for: .tabBar).tag(TabBarItem.view)
                screen(.library).toolbar(.hidden, for: .tabBar).tag(TabBarItem.library)
                screen(.statistic).toolbar(.hidden, for: .tabBar).tag(TabBarItem.statistic)
                screen(.setting).toolbar(.hidden, for: .tabBar).tag(TabBarItem.setting)
            }
        }
    }

    private var headerBackground: some View {
        UnevenRoundedRectangle(bottomLeadingRadius: 30, bottomTrailingRadius: 30)
            .fill(.color1)
            .ignoresSafeArea(edges: .top)
    }

    private func dualLayout(width: CGFloat, trailingInset: CGFloat) -> some View {
        let right = viewModel.tabs.right
        return VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 0) {
                VStack(spacing: 0) { header(for: .quick, split: true) }
                    .frame(width: width / 2)
                VStack(spacing: 0) { header(for: right, split: true) }
                    .frame(width: width / 2)
            }
            .padding(.vertical, 10)
            .background { headerBackground }
            .zIndex(2)

            withSideBar(.dual, trailingInset: trailingInset) {
                GeometryReader { area in
                    HStack(spacing: 1) {
                        screen(.quick)
                            .frame(width: (area.size.width - 1) / 2, height: area.size.height)
                            .clipped()
                        screen(right)
                            .frame(width: (area.size.width - 1) / 2, height: area.size.height)
                            .clipped()
                    }
                    .overlay { Rectangle().fill(Color(uiColor: .separator)).frame(width: 1).allowsHitTesting(false) }
                }
            }
        }
        .environment(\.horizontalSizeClass, .compact)
    }

    private func withSideBar<Content: View>(_ layout: OrderedTabLayout, trailingInset: CGFloat,
                                            @ViewBuilder content: @escaping () -> Content) -> some View {
        GeometryReader { row in
            HStack(alignment: .bottom, spacing: 0) {
                content().frame(maxWidth: .infinity, maxHeight: .infinity)
                TabBar(viewModel: viewModel, layout: layout)
            }
            .padding(.trailing, rightBarClearance(in: row, inset: trailingInset, layout: layout))
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .ignoresSafeArea(.container, edges: .trailing)
    }

    // Use the space below the side status bar unless a system control overlaps the tabs.
    private func rightBarClearance(in row: GeometryProxy, inset: CGFloat, layout: OrderedTabLayout) -> CGFloat {
        let size = TabBar.sideBarSize(for: layout)
        if #available(iOS 27.1, *) {
            let bar = CGRect(x: row.size.width - size.width, y: row.size.height - size.height,
                             width: size.width, height: size.height)
            if row.reservedRegions(kind: .occlusion).contains(where: { $0.frame.intersects(bar) }) {
                return inset
            }
        }
        // Only the rail can extend past the safe area, never the pane content.
        return max(0, inset - size.width)
    }

    @ViewBuilder
    private func header(for tab: TabBarItem, split: Bool = false) -> some View {
        if !(viewModel.showMorning && tab == .quick && !viewModel.tutorial.isActive) {
            let standardInset: CGFloat = split ? 14 : K.horizontal_padding
            TopBar(viewModel: viewModel, dayPlannerVM: dayPlannerVM, statViewModel: statViewModel,
                   paneTab: split ? tab : nil)
                .padding(.horizontal, tab == .setting && settingsInset > 0 ? settingsInset : standardInset)
                .padding(.vertical, !split && prefersSideTabs && horizontalSizeClass == .compact ? 10 : 0)
                .padding(.bottom, tab == .view && (split || prefersSideTabs || horizontalSizeClass == .regular) ? 10 : 0)
                .background { if !split { headerBackground } }
                .onTapGesture { searchTyping = false }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: tab)
                .zIndex(2)
        }
    }

    @ViewBuilder
    private func screen(_ tab: TabBarItem) -> some View {
        switch tab {
        case .quick: QuickFinishView(viewModel: viewModel, dayPlannerVM: dayPlannerVM)
        case .view: CompletedEventsView(viewModel: viewModel)
        case .library: LibraryEditorView(viewModel: viewModel)
        case .statistic:
            Stat(appViewModel: viewModel, viewModel: statViewModel, dayPlannerVM: dayPlannerVM)
                .showCase(.statistics)
        case .setting:
            SettingView(viewModel: viewModel, usesInsetCards: settingsInset > 0)
                .padding(.horizontal, settingsInset)
        }
    }

    private var preferredCalendar: Calendar {
        var calendar = Calendar.autoupdatingCurrent
        calendar.firstWeekday = MyCalendar.resolvedFirstWeekday(firstWeekday)
        return calendar
    }

    private func refreshCurrentDay() {
        let today = MyCalendar.getToday()
        viewModel.refreshMorning(for: today, hasMorningCategory: !morningCategories.isEmpty)
        if dayPlannerVM.currentDate != today {
            dayPlannerVM.setCurrentDate(to: today)
        }
    }

}
