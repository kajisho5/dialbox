import Foundation
import HealthKit
import WatchKit

/// 文字盤に出す値（電池、歩数、距離、カロリー）を集める。
@MainActor
final class WatchValues: ObservableObject {
    @Published private(set) var values = LiveValues()
    /// ヘルスケアを読めなかった理由（文字盤えらびの画面に出す）
    @Published private(set) var healthProblem: String?

    private let health = HKHealthStore()
    private static let refreshSeconds: UInt64 = 60

    private static let readTypes: Set<HKObjectType> = [
        HKQuantityType(.stepCount), HKQuantityType(.distanceWalkingRunning), HKQuantityType(.activeEnergyBurned),
        HKObjectType.activitySummaryType(),
    ]

    /// 画面に出ている間、1 分ごとに値を取り直す。呼び出し元の task が止まると終わる
    func run(needsHealth: Bool) async {
        WKInterfaceDevice.current().isBatteryMonitoringEnabled = true
        var healthReady = false
        // 前に出していた文字盤のお知らせを残さない
        healthProblem = nil
        if needsHealth {
            if HKHealthStore.isHealthDataAvailable() {
                do {
                    try await health.requestAuthorization(toShare: [], read: Self.readTypes)
                    healthReady = true
                    healthProblem = nil
                } catch {
                    healthProblem = "ヘルスケアの許可を求められません：\(error.localizedDescription)"
                }
            } else {
                healthProblem = "この Watch ではヘルスケアを使えません"
            }
        }
        while !Task.isCancelled {
            await refresh(health: healthReady)
            do { try await Task.sleep(nanoseconds: Self.refreshSeconds * 1_000_000_000) } catch { return }
        }
    }

    private func refresh(health healthReady: Bool) async {
        var next = values
        let level = WKInterfaceDevice.current().batteryLevel
        next.battery = level >= 0 ? Double(level) : nil   // 取れない時は -1 が返る
        if healthReady {
            do {
                next.steps = try await todaySum(.stepCount, unit: .count())
                next.distanceMeters = try await todaySum(.distanceWalkingRunning, unit: .meter())
                next.activeEnergy = try await todaySum(.activeEnergyBurned, unit: .kilocalorie())
                next.activeEnergyGoal = try await energyGoal()
                healthProblem = nil
            } catch {
                healthProblem = "ヘルスケアを読めません：\(error.localizedDescription)"
            }
        }
        if next != values { values = next }
    }

    private func todaySum(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit) async throws -> Double {
        let start = Calendar.current.startOfDay(for: Date())
        let predicate = HKQuery.predicateForSamples(withStart: start, end: Date(), options: .strictStartDate)
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsQuery(quantityType: HKQuantityType(identifier), quantitySamplePredicate: predicate,
                                          options: .cumulativeSum) { _, statistics, error in
                if let error {
                    // きょうの記録がまだ 1 件も無い時は「データなし」が返る。これは失敗ではなく 0
                    if (error as? HKError)?.code == .errorNoData {
                        continuation.resume(returning: 0)
                    } else {
                        continuation.resume(throwing: error)
                    }
                    return
                }
                continuation.resume(returning: statistics?.sumQuantity()?.doubleValue(for: unit) ?? 0)
            }
            health.execute(query)
        }
    }

    /// きょうのムーブの目標（kcal）。まだ記録が無い日は nil
    private func energyGoal() async throws -> Double? {
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month, .day], from: Date())
        components.calendar = calendar
        let predicate = HKQuery.predicateForActivitySummary(with: components)
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKActivitySummaryQuery(predicate: predicate) { _, summaries, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: summaries?.first?.activeEnergyBurnedGoal.doubleValue(for: .kilocalorie()))
                }
            }
            health.execute(query)
        }
    }
}
