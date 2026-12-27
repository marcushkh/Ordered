//
//  SettingView.swift
//  Ordered
//
//  Created by Kai Hin Hung on 12/3/2025.
//

import SwiftUI

struct SettingView: View{
    @ObservedObject var viewModel: ContentViewModel
    var usesInsetCards = false

    private var cardBackground: Color? { usesInsetCards ? Color.color5 : nil }

    private var currentAnimation: CompletionAnimationStyle {
        CompletionAnimationStyle.resolved(completionAnimation)
    }

    @AppStorage("DayStartTime") private var dayStartTime = MyCalendar.defaultDayStartHour
    @AppStorage("FirstWeekday") private var firstWeekday = 0
    
    @AppStorage(CompletionAnimationStyle.preferenceKey) private var completionAnimation = CompletionAnimationStyle.partyPopper.rawValue
    @State private var previewID = UUID()

    var body: some View{
        
        List {
            SwiftUI.Section("Event completion") {
                Picker("Animation", selection: $completionAnimation) {
                    ForEach(CompletionAnimationStyle.allCases) { style in
                        Text(style.title).tag(style.rawValue)
                    }
                }
                .pickerStyle(.menu)
                .tint(.cPrimary)

                if currentAnimation != .partyPopper {
                    CompletionStampColorPicker(viewModel: viewModel)
                }
                HStack {
                    EventCompletionIcon(
                        icon: "🎉", eventID: nil, fontSize: 32, draftID: previewID,
                        previewStyle: currentAnimation
                    )
                        .frame(width: 100, height: 100)
                    Spacer()
                    Button("Preview animation") {
                        HapticFeedback.soft()
                        EventCompletionCelebrations.shared.celebrate(draftID: previewID)
                    }
                    .buttonStyle(.borderless)
                    .tint(.cPrimary)
                }
            }
            .listRowBackground(cardBackground)
            SwiftUI.Section {
                Picker("First day of week", selection: Binding(
                    get: { (0...2).contains(firstWeekday) ? firstWeekday : 0 },
                    set: { firstWeekday = $0 }
                )) {
                    Text("System Default").tag(0)
                    ForEach(1...2, id: \.self) { day in
                        Text(Calendar.autoupdatingCurrent.weekdaySymbols[day - 1]).tag(day)
                    }
                }
                .pickerStyle(.menu)
                .tint(.cPrimary)
                
                Picker("Day starts at", selection: $dayStartTime) {
                    ForEach(0..<24, id: \.self) { hour in
                        Text(hourLabel(hour)).tag(hour)
                    }
                }
                .pickerStyle(.menu)
                .tint(.cPrimary)
            }
            .listRowBackground(cardBackground)
            ReminderSettingsSection()
                .listRowBackground(cardBackground)
        }
        .scrollContentBackground(usesInsetCards ? .hidden : .automatic)
        .onAppear { completionAnimation = CompletionAnimationStyle.resolved(completionAnimation).rawValue }
        .onDisappear {
            EventCompletionCelebrations.shared.cancel(draftID: previewID)
        }
        .contentMargins(.bottom, 80, for: .scrollContent)
        .ignoresSafeArea(.container, edges: .bottom)
    }

    private func hourLabel(_ hour: Int) -> String {
        let date = Calendar.current.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: hour)) ?? .now
        return date.formatted(date: .omitted, time: .shortened)
    }
}
