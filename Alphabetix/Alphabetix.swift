//
//  TinyCalenderApp.swift
//  TinyCalender
//
//  Created by Zero IT Solutions on 02/01/23.
//

import SwiftUI

@main
struct Alphabetix: App {
    @StateObject private var bookings = BookingStore()

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(bookings)
                .environmentObject(bookings.personal)
                .task {
                    // StoreKitTest must configure its session before the first StoreKit call.
                    guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else { return }
                    await bookings.listen()
                }
        }
    }
}
