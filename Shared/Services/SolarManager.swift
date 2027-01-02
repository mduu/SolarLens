import SwiftUI

@MainActor
class SolarManager: EnergyManager {
    static let shared = SolarManager()

    nonisolated init() {}

    /// True while the current async context is running *inside* the
    /// serialized login task (i.e. `performLogin()`'s refresh/doLogin call
    /// chain). Used by `handleOnTokenExpired()` to tell "my own refresh call
    /// returned 401" (must NOT await the login task → deadlock) apart from
    /// "some unrelated request raced with a login" (can safely await it).
    @TaskLocal static var isInsideLoginTask: Bool = false

    private var expireAt: Date?
    private var accessClaims: [String]?
    private var activeRefreshTask: Task<Bool, Never>?
    private var activeLoginTask: Task<Void, Error>?
    private var activeSystemInfoTask: Task<Void, Error>?
    private lazy var solarManagerApi = SolarManagerApi(onTokenExpired: { [weak self] in
        await self?.handleOnTokenExpired() ?? false
    })
    private var systemInformation: V1User?
    nonisolated(unsafe) private(set) var installationCountry: String?
    private var sensorInfos: [SensorInfosV1Response]?
    private var sensorInfosUpdatedAt: Date?

    func login(username: String, password: String) async -> Bool {
        return await doLogin(email: username, password: password)
    }

    func fetchOverviewData(lastOverviewData: OverviewData?) async throws
        -> OverviewData
    {
        try await ensureSensorInfosAreCurrent()

        guard let systemInformation else {
            return lastOverviewData ?? OverviewData.empty()
        }

        // Fire both independent REST calls in parallel; wall-clock time is
        // max(chart, stream) instead of chart+stream. Today's aggregated
        // statistics are fetched separately via `fetchTodayStatistics()` so
        // the core numbers don't wait on the slower aggregation endpoint.
        async let chartPromise = solarManagerApi.getV1Chart(
            solarManagerId: systemInformation.sm_id
        )
        async let streamPromise = solarManagerApi.getV3StreamGateway(
            solarManagerId: systemInformation.sm_id
        )

        let chart = try await chartPromise
        let streamSensorInfos = try await streamPromise

        if let chart {
            let batteryChargingRate = chart.battery.map {
                $0.batteryCharging - $0.batteryDischarging
            }

            let lastUpdated = parseSolarManagerDateTime(chart.lastUpdate)

            let isAnyCarCharing = getIsAnyCarCharing(
                streamSensors: streamSensorInfos
            )

            let overviewData = OverviewData.init(
                currentSolarProduction: Int(chart.production),
                currentOverallConsumption: Int(chart.consumption),
                currentBatteryLevel: chart.battery != nil ? Int(chart.battery!.capacity) : nil,
                currentBatteryChargeRate: chart.battery != nil ? Int(batteryChargingRate ?? 0) : nil,
                currentSolarToGrid: Int(
                    chart
                        .arrows?.first(
                            where: { $0.direction == .fromPVToGrid }
                        )?.value ?? 0
                ),
                currentGridToHouse: Int(
                    chart
                        .arrows?.first(
                            where: { $0.direction == .fromGridToConsumer }
                        )?.value ?? 0
                ),
                currentSolarToHouse: Int(
                    chart
                        .arrows?.first(
                            where: { $0.direction == .fromPVToConsumer }
                        )?.value ?? 0
                ),
                solarProductionMax: (systemInformation.kWp ?? 0.0) * 1000,
                hasConnectionError: false,
                lastUpdated: lastUpdated,
                lastSuccessServerFetch: Date(),
                isAnyCarCharing: isAnyCarCharing,
                chargingStations: sensorInfos?
                    .filter { sensorInfo in sensorInfo.isCarCharging() }
                    .map {
                        let streamInfo = streamSensorInfos?.deviceById(
                            $0._id
                        )

                        return ChargingStation.init(
                            id: $0._id,
                            name: $0.getSensorName(),
                            chargingMode: $0.data?.chargingMode
                                ?? ChargingMode.off,
                            priority: $0.priority,
                            currentPower: Int(streamInfo?.power ?? 0),
                            signal: $0.signal
                        )
                    } ?? [],
                devices: sensorInfos?
                    .filter { sensorInfo in sensorInfo.isDevice() }
                    .map { sensorInfo in
                        let id = sensorInfo._id
                        let streamInfo = streamSensorInfos?.devices.first {
                            streamInfo in
                            streamInfo._id == id
                        }

                        return mapDevice(sensorInfo, streamInfo)
                    } ?? [],
                cars: mapCars(streamSensorInfos: streamSensorInfos)
            )

            overviewData.hasAnyHeatpump = !getHeatpumpSensorIds().isEmpty
            overviewData.hasAnyBoiler = !getBoilerSensorIds().isEmpty

            overviewData.isAriaAvailable = AriaAvailability.isAvailable(
                smId: systemInformation.sm_id,
                license: systemInformation.license,
                currentChargingModes: overviewData.chargingStations.map(\.chargingMode),
                currentBatteryModes: overviewData.devices.compactMap {
                    $0.batteryInfo?.modeInfo.batteryMode
                }
            )

            return overviewData
        }

        let errorOverviewData =
            lastOverviewData
            ?? OverviewData.empty()

        errorOverviewData.hasConnectionError = true

        return errorOverviewData
    }

    func fetchTodayStatistics() async throws -> TodayStatistics? {
        try await ensureLoggedIn()
        try await ensureSmId()

        guard let systemInformation else { return nil }

        let stats = try await solarManagerApi.getV1Statistics(
            solarManagerId: systemInformation.sm_id,
            from: Date.todayStartOfDay(),
            to: Date.todayEndOfDay(),
            accuracy: .high
        )

        guard let stats else { return nil }

        return TodayStatistics(
            selfConsumption: stats.selfConsumption,
            selfConsumptionRate: stats.selfConsumptionRate,
            autarchyDegree: stats.autarchyDegree,
            production: stats.production,
            consumption: stats.consumption
        )
    }

    func fetchChargingData() async throws -> CharingInfoData {
        try await ensureLoggedIn()
        try await ensureSmId()
        try await ensureSensorInfosAreCurrent()

        let chargingStationSensorIds = getCharingStationSensorIds()
        var total: Double? = nil
        var perSensor: [String: Double] = [:]

        // Get todays charing amount from all charging stations
        for chargingStationSensorId in chargingStationSensorIds {
            let chargingStationSensorData =
                try? await solarManagerApi.getV1ConsumptionSensor(
                    sensorId: chargingStationSensorId
                )

            if let data = chargingStationSensorData {
                total = (total ?? 0) + data.totalConsumption
                perSensor[chargingStationSensorId] = data.totalConsumption
            }
        }

        // Get current charging power
        let overviewData = try? await fetchOverviewData(lastOverviewData: nil)

        var current: Int? = nil
        if let data = overviewData {
            current = data.chargingStations
                .map { station in station.currentPower }
                .reduce(0, +)
        }

        print(
            "Got charging data: 24h: \(String(describing: total)), current: \(String(describing: current))"
        )

        return .init(
            totalCharedToday: total,
            currentCharging: current,
            chargedTodayPerSensorId: perSensor
        )
    }

    func fetchCarChargingTotal(period: Period) async throws -> Double {
        try await fetchSensorTotalsBy(
            ids: getCharingStationSensorIds(), period: period
        )
    }

    func fetchHeatpumpTotal(period: Period) async throws -> Double {
        try await fetchSensorTotalsBy(
            ids: getHeatpumpSensorIds(), period: period
        )
    }

    func fetchBoilerTotal(period: Period) async throws -> Double {
        try await fetchSensorTotalsBy(
            ids: getBoilerSensorIds(), period: period
        )
    }

    func fetchCarChargingTotal(from: Date, to: Date) async throws -> Double? {
        try await fetchSensorTotalsBy(
            ids: getCharingStationSensorIds(), from: from, to: to
        )
    }

    func fetchHeatpumpTotal(from: Date, to: Date) async throws -> Double? {
        try await fetchSensorTotalsBy(
            ids: getHeatpumpSensorIds(), from: from, to: to
        )
    }

    func fetchBoilerTotal(from: Date, to: Date) async throws -> Double? {
        try await fetchSensorTotalsBy(
            ids: getBoilerSensorIds(), from: from, to: to
        )
    }

    func fetchChargingHistory(from: Date, to: Date) async throws -> [ChargingHistory] {
        guard let plan = DeviceRangeSamplingPlan(from: from, to: to) else {
            return []
        }

        try await ensureLoggedIn()
        try await ensureSmId()
        try await ensureSensorInfosAreCurrent()

        var result: [ChargingHistory] = []
        for stationId in getCharingStationSensorIds() {
            var points: [ChargingHistoryPoint] = []
            for chunk in plan.chunks {
                let response = try await solarManagerApi.getV3DeviceDataRange(
                    device: stationId,
                    from: chunk.start,
                    to: chunk.end,
                    interval: plan.interval
                )
                points += response?.data.map { dataPoint in
                    ChargingHistoryPoint(
                        date: RestDateHelper.date(from: dataPoint.t) ?? Date(),
                        powerW: max(dataPoint.power, 0),
                        energyWh: max(dataPoint.iWh, 0)
                    )
                } ?? []
            }
            result.append(ChargingHistory(stationId: stationId, points: points))
        }
        return result
    }

    func fetchSolarDetails() async throws -> SolarDetailsData {
        try await ensureSmId()

        guard let systemInformation else {
            return SolarDetailsData(
                todaySolarProduction: nil,
                forecastToday: nil,
                forecastTomorrow: nil,
                forecastDayAfterTomorrow: nil
            )
        }

        async let todayStatisticsResult = solarManagerApi.getV1Statistics(
            solarManagerId: systemInformation.sm_id,
            from: Date.todayStartOfDay(),
            to: Date.todayEndOfDay(),
            accuracy: .high
        )

        async let forecastResult = solarManagerApi.getV3ForecastGateway(
            solarManagerId: systemInformation.sm_id
        )

        let todayStatistics = try? await todayStatisticsResult
        let forecast: ForecastV3Response? = try? await forecastResult

        let dailyForecast = getCumSumPerLocalStartOfDay(
            data: forecast?.data ?? []
        )

        let now = Date()
        let today = Calendar.current.startOfDay(for: now)
        guard let tomorrowDate = Calendar.current.date(byAdding: .day, value: 1, to: now),
            let afterTomorrowDate = Calendar.current.date(byAdding: .day, value: 2, to: now)
        else {
            throw EnergyManagerClientError.invalidDateCalculation
        }
        let tomorrow = Calendar.current.startOfDay(for: tomorrowDate)
        let afterTomorrow = Calendar.current.startOfDay(for: afterTomorrowDate)

        let todaysData =
            dailyForecast[today] ?? ForecastItem(min: 0, max: 0, expected: 0)
        let tomorrowData =
            dailyForecast[tomorrow] ?? ForecastItem(min: 0, max: 0, expected: 0)
        let afterTomorrowData =
            dailyForecast[afterTomorrow]
            ?? ForecastItem(min: 0, max: 0, expected: 0)

        return SolarDetailsData(
            todaySolarProduction: todayStatistics?.production,
            forecastToday: todaysData,
            forecastTomorrow: tomorrowData,
            forecastDayAfterTomorrow: afterTomorrowData
        )

    }

    func fetchMainData(from: Date, to: Date, interval: Int = 300) async throws -> MainData {
        try await ensureSmId()

        guard let smId = systemInformation?.sm_id else {
            throw EnergyManagerClientError.systemInformationNotFound
        }

        print("Fetching gateway consumptions&productions ...")

        let mainData = try await solarManagerApi.getV3UserDataRange(
            solarManagerId: smId,
            from: from,
            to: to,
            interval: interval
        )

        print("Fetched gateway consumptions&productions.")

        return MainData(
            data: mainData?.data
                .map {
                    MainDataItem.init(
                        date: RestDateHelper.date(from: $0.t) ?? Date(),
                        consumptionWatts: $0.cW,
                        consumptionOverTimeWatthours: $0.cWh,
                        productionWatts: $0.pW,
                        productionOverTimeWatthours: $0.pWh,
                        batteryLevel: Int($0.soc ?? 0),
                        importedOverTimeWhatthours: $0.iWh,
                        exportedOverTimeWhatthours: $0.eWh,
                        batteryChargedWh: $0.bcWh,
                        batteryDischargedWh: $0.bdWh
                    )
                }
                ?? []
        )
    }

    func fetchTariff() async throws -> TariffV1Response? {
        try await ensureSmId()

        guard let smId = systemInformation?.sm_id else {
            return nil
        }

        return try await solarManagerApi.getV1TariffGateway(solarManagerId: smId)
    }

    func fetchDetailedTariffs() async throws -> TariffSettingsV3Response? {
        try await ensureSmId()

        guard let smId = systemInformation?.sm_id else {
            return nil
        }

        return try await solarManagerApi.getV3Tariffs(solarManagerId: smId)
    }

    func fetchDynamicTariff() async throws -> DynamicTariffResponse? {
        try await ensureSmId()

        guard let smId = systemInformation?.sm_id else {
            return nil
        }

        return try await solarManagerApi.getV3DynamicTariff(solarManagerId: smId)
    }

    func fetchBatteryHistory(from: Date, to: Date) async throws -> [BatteryHistory] {
        try await ensureSensorInfosAreCurrent()

        guard let sensorInfos = self.sensorInfos else {
            return []
        }

        let batterySensorIds =
            sensorInfos
            .filter { $0.isBattery() }
            .map { $0._id }

        guard !batterySensorIds.isEmpty else {
            return []
        }

        var result: [BatteryHistory] = []  // Array to hold the results
        for batterySensorId in batterySensorIds {
            let response = try await solarManagerApi.getV3DeviceDataRange(
                device: batterySensorId,
                from: from,
                to: to
            )

            let items: [BatteryHistoryItem] =
                response?.data.map { dataPoint in
                    let power = dataPoint.power
                    let chargedW = max(power, 0)
                    let dischargedW = abs(min(power, 0))

                    return BatteryHistoryItem(
                        date: RestDateHelper.date(from: dataPoint.t)
                            ?? Date(),
                        energyDischargedWh: dataPoint.eWh,
                        energyChargedWh: dataPoint.iWh,
                        averagePowerDischargedW: dischargedW,
                        averagePowerChargedW: chargedW
                    )
                } ?? []

            let batteryHistory = BatteryHistory(
                batterySensorId: batterySensorId,
                items: items
            )

            result.append(batteryHistory)
        }

        return result
    }

    func fetchServerInfo() async throws -> ServerInfo {
        try await ensureSystemInfomation()

        guard let systemInformation = systemInformation else {
            throw EnergyManagerClientError.systemInformationNotFound
        }

        return ServerInfo(
            status: systemInformation.status,
            language: systemInformation.language,
            lastname: systemInformation.last_name,
            firstname: systemInformation.first_name,
            email: systemInformation.email,
            country: systemInformation.country,
            license: systemInformation.license,
            city: systemInformation.city,
            street: systemInformation.street,
            zip: systemInformation.zip,
            kWp: systemInformation.kWp,
            energyAssistantEnable: systemInformation.energy_assistant_enable,
            userId: systemInformation.user_id,
            registrationDate: parseSolarManagerDateTime(
                systemInformation.registration_date
            ),
            deviceCount: systemInformation.device_count,
            carCount: systemInformation.car_count,
            smId: systemInformation.sm_id,
            gatewayId: systemInformation.gateway_id,
            installationFinished: systemInformation.installation_finished,
            hardwareVersion: systemInformation.hardware_version,
            softwareVersion: systemInformation.firmware_version,
            signal: systemInformation.signal == "connected",
            installer: systemInformation.installer
        )
    }

    func fetchEnergyOverview() async throws -> EnergyOverview {
        try await ensureSystemInfomation()

        let response = try? await solarManagerApi.getV1Overview()
        guard let response else {
            return EnergyOverview()
        }

        return EnergyOverview(
            loaded: true,
            plants: response.plants,
            supportContracts: response.supportContracts,
            production: EnergyProduction(
                today: response.production?.today,
                last7Days: response.production?.last7Days,
                thisMonth: response.production?.thisMonth,
                thisYear: response.production?.thisYear
            ),
            consumption: EnergyConsumption(
                today: response.consumption?.today,
                last7Days: response.consumption?.last7Days,
                thisMonth: response.consumption?.thisMonth,
                thisYear: response.consumption?.thisYear,
                lastMonth: response.consumption?.lastMonth,
                lastYear: response.consumption?.lastYear,
                overall: response.consumption?.overall
            ),
            autarchy: EnergyAutarchy(
                last24hr: response.autarchy?.last24hr ?? 0,
                lastMonth: response.autarchy?.lastMonth ?? 0,
                lastYear: response.autarchy?.lastYear ?? 0,
                overall: response.autarchy?.overall ?? 0
            ),
            totalEnergy: EnergyTotalEnergy(
                carChargers: EnergyCarChargers(
                    total: response.totalEnergy?.carChargers?.total ?? 0,
                    today: response.totalEnergy?.carChargers?.today ?? 0,
                    last7Days: response.totalEnergy?.carChargers?.last7Days ?? 0
                ),
                waterHeaters: EnergyWaterHeaters(
                    total: response.totalEnergy?.waterHeaters?.total ?? 0,
                    today: response.totalEnergy?.waterHeaters?.today ?? 0,
                    last7Days: response.totalEnergy?.waterHeaters?.last7Days ?? 0
                ),
                heatpumps: EnergyHeadpumps(
                    total: response.totalEnergy?.heatpumps?.total ?? 0,
                    today: response.totalEnergy?.heatpumps?.today ?? 0,
                    last7Days: response.totalEnergy?.heatpumps?.last7Days ?? 0
                ),
                v2xChargers: EnergyV2xChargers(
                    total: response.totalEnergy?.v2xChargers?.total ?? 0,
                    charged: EnergyChargingInfo(
                        today: response.totalEnergy?.v2xChargers?.charged.today ?? 0,
                        last7Days: response.totalEnergy?.v2xChargers?.charged.last7Days ?? 0
                    ),
                    discharged: EnergyChargingInfo(
                        today: response.totalEnergy?.v2xChargers?.discharged.today ?? 0,
                        last7Days: response.totalEnergy?.v2xChargers?.discharged.last7Days ?? 0
                    )
                )
            )
        )
    }

    func fetchStatisticsOverview() async throws -> StatisticsOverview {
        try await ensureSystemInfomation()

        let now = Date()
        let calendar = Calendar.current

        guard let last7DaysDate = calendar.date(byAdding: .day, value: -7, to: now),
              let last30DaysDate = calendar.date(byAdding: .month, value: -1, to: now),
              let last365DaysDate = calendar.date(byAdding: .year, value: -1, to: now) else {
            throw EnergyManagerClientError.invalidDateCalculation
        }

        async let last7Days = fetchStatistics(
            from: last7DaysDate,
            to: Date(),
            accuracy: .medium
        )

        async let last30Days = fetchStatistics(
            from: last30DaysDate,
            to: Date(),
            accuracy: .medium
        )

        async let last365Days = fetchStatistics(
            from: last365DaysDate,
            to: Date(),
            accuracy: .low
        )

        async let overallStatsTask = fetchStatistics(
            from: systemInformation?.registrationDate,
            to: Date(),
            accuracy: .high
        )

        return StatisticsOverview(
            week: (try? await last7Days) ?? Statistics(),
            month: (try? await last30Days) ?? Statistics(),
            year: (try? await last365Days) ?? Statistics(),
            overall: (try? await overallStatsTask) ?? Statistics()
        )
    }

    func fetchStatistics(from: Date?, to: Date, accuracy: Accuracy) async throws -> Statistics? {
        try await ensureSmId()

        guard let registrationDate = systemInformation?.registrationDate,
            let smId = systemInformation?.sm_id
        else {
            return nil
        }

        let from = from ?? registrationDate

        let result = try? await solarManagerApi.getV1Statistics(
            solarManagerId: smId,
            from: from,
            to: to,
            accuracy: accuracy
        )

        guard let result else {
            return Statistics()
        }

        return Statistics(
            consumption: result.consumption,
            production: result.production,
            selfConsumption: result.selfConsumption,
            selfConsumptionRate: result.selfConsumptionRate,
            autarchyDegree: result.autarchyDegree
        )
    }

    func setCarChargingMode(
        sensorId: String,
        carCharging: ControlCarChargingRequest
    ) async throws
        -> Bool
    {
        try await ensureSensorInfosAreCurrent()

        do {
            try await solarManagerApi.putControlCarCharger(
                sensorId: sensorId,
                control: carCharging
            )
            return true
        } catch {
            return false
        }
    }

    func setSensorPriority(
        sensorId: String,
        priority: Int
    ) async throws -> Bool {
        try await ensureLoggedIn()
        try await ensureSmId()
        try await ensureSensorInfosAreCurrent()

        do {
            try await solarManagerApi.putConfigurationSensorPriority(
                sensorId: sensorId,
                priority: .init(priority: priority)
            )
            return true
        } catch {
            return false
        }
    }

    func setBatteryMode(
        sensorId: String,
        batteryModeInfo: BatteryModeInfo
    ) async throws -> Bool {
        try await ensureLoggedIn()
        try await ensureSmId()
        try await ensureSensorInfosAreCurrent()

        let tariff = batteryModeInfo.tariff
        // Only sent with Aria itself: the values fall back to defaults when
        // Solar Manager did not report them.
        let isAria = batteryModeInfo.batteryMode == .Aria

        let controlBody = ControlBatteryV2Request(
            batteryMode: batteryModeInfo.batteryMode.rawValue,
            batteryManualMode: batteryModeInfo.batteryManualMode.rawValue,
            upperSocLimit: batteryModeInfo.upperSocLimit,
            lowerSocLimit: batteryModeInfo.lowerSocLimit,
            powerCharge: batteryModeInfo.powerCharge,
            powerDischarge: batteryModeInfo.powerDischarge,
            dischargeSocLimit: batteryModeInfo.dischargeSocLimit,
            chargingSocLimit: batteryModeInfo.chargingSocLimit,
            morningSocLimit: batteryModeInfo.morningSocLimit,
            peakShavingSocDischargeLimit: batteryModeInfo.peakShavingSocDischargeLimit,
            peakShavingSocMaxLimit: batteryModeInfo.peakShavingSocMaxLimit,
            peakShavingMaxGridPower: batteryModeInfo.peakShavingMaxGridPower,
            peakShavingRechargePower: batteryModeInfo.peakShavingRechargePower,
            tariffPriceLimit: tariff.priceLimit,
            tariffPriceLimitSocMax: tariff.priceLimitSocMax,
            tariffPriceLimitForecast: tariff.priceLimitForecast,
            tariffPriceLimitSocMin: tariff.priceLimitSocMin,
            tariffPriceMode: tariff.priceMode,
            tariffAbsoluteChargeLimit: tariff.absoluteChargeLimit,
            tariffAbsoluteDischargeLimit: tariff.absoluteDischargeLimit,
            tariffPercentageChargeLimit: tariff.percentageChargeLimit,
            tariffPercentageDischargeLimit: tariff.percentageDischargeLimit,
            tariffOffsetChargeLimit: tariff.offsetChargeLimit,
            tariffOffsetDischargeLimit: tariff.offsetDischargeLimit,
            tariffDischargeSocLimit: tariff.dischargeSocLimit,
            standardStandaloneAllowed: batteryModeInfo.standardStandaloneAllowed,
            standardLowerSocLimit: batteryModeInfo.standardLowerSocLimit,
            standardUpperSocLimit: batteryModeInfo.standardUpperSocLimit,
            mpcLowerSocLimit: isAria ? batteryModeInfo.ariaLowerSocLimit : nil,
            mpcUpperSocLimit: isAria ? batteryModeInfo.ariaUpperSocLimit : nil,
            mpcChargingFromGrid: isAria ? batteryModeInfo.ariaChargingFromGrid : nil
        )

        do {
            try await solarManagerApi.putControlBattery(
                sensorId: sensorId,
                control: controlBody
            )
            sensorInfosUpdatedAt = nil
            return true
        } catch {
            return false
        }
    }

    private func ensureLoggedIn() async throws {
        // Fast path: token is still valid, no serialization needed.
        if KeychainHelper.accessToken != nil, let expireAt = expireAt, expireAt > Date() {
            return
        }

        // Serialize all refresh/login attempts so only one runs at a time.
        // Concurrent callers wait for the in-flight attempt instead of
        // firing competing refresh requests (which would invalidate each
        // other's tokens on the server).
        if let existingTask = activeLoginTask {
            try await existingTask.value
            return
        }

        let task = Task<Void, Error> { @MainActor in
            try await SolarManager.$isInsideLoginTask.withValue(true) {
                try await performLogin()
            }
        }

        activeLoginTask = task
        defer { activeLoginTask = nil }
        try await task.value
    }

    /// Performs the actual refresh-or-login sequence. Must only be called
    /// from within a serialized `activeLoginTask`.
    private func performLogin() async throws {
        // Re-check after acquiring the serialization lock – a previous
        // caller may have already refreshed the token.
        if KeychainHelper.accessToken != nil, let expireAt = expireAt, expireAt > Date() {
            return
        }

        let refreshToken = KeychainHelper.refreshToken

        if let refreshToken = refreshToken {
            print("Refresh token exists. Refreshing access-token...")

            do {
                let refreshResponse = try await solarManagerApi.refresh(
                    refreshToken: refreshToken
                )

                self.expireAt =
                    refreshResponse.expiresIn > 0
                    ? Date().addingTimeInterval(
                        TimeInterval(refreshResponse.expiresIn)
                    )
                    : Date().addingTimeInterval(86400)

                self.accessClaims = refreshResponse.accessClaims

                if let expireAt = expireAt, expireAt > Date() {
                    print("Refresh auth-token succeeded. Token will expire at \(expireAt)")
                    return
                }

                print("🟢🔑 Refresh access-token succeeded.")
                return
            } catch {
                print(
                    "🟡🔑 Refresh access-token failed. Will perform a regular login."
                )
            }
        }

        let credentials = KeychainHelper.loadCredentials()

        guard let username = credentials.username, !username.isEmpty,
            let password = credentials.password, !password.isEmpty
        else {
            print("No credentials found!")
            throw EnergyManagerClientError.loginFailed
        }

        print("Perform login")

        let loginSuccess = await doLogin(email: username, password: password)

        if !loginSuccess {
            print(
                "🔴🔑 Regular login failed. Will throw an error."
            )

            throw EnergyManagerClientError.loginFailed
        }
    }

    private func ensureSmId() async throws {
        try await ensureSystemInfomation()
    }

    private func ensureSystemInfomation() async throws {
        if self.systemInformation != nil {
            return
        }

        // Serialize concurrent callers so only one fetches system info.
        if let existingTask = activeSystemInfoTask {
            try await existingTask.value
            return
        }

        let task = Task<Void, Error> { @MainActor in
            // Re-check after acquiring serialization
            if self.systemInformation != nil {
                return
            }

            print("Requesting System Information ...")

            try await ensureLoggedIn()

            let users = try await solarManagerApi.getV1Users()
            let firstUser = users?.first
            if firstUser == nil {
                throw EnergyManagerClientError.systemInformationNotFound
            }

            self.systemInformation = firstUser
            self.installationCountry = firstUser?.country
            print(
                "System Informaton loaded. SMID: \(self.systemInformation?.sm_id ?? "<NONE>")"
            )
        }

        activeSystemInfoTask = task
        defer { activeSystemInfoTask = nil }
        try await task.value
    }

    private func ensureSensorInfosAreCurrent() async throws {
        try await ensureLoggedIn()
        try await ensureSmId()

        if let sensorInfos = sensorInfos,
            let sensorInfosUpdatedAt = sensorInfosUpdatedAt,
            Date.now < sensorInfosUpdatedAt.addingTimeInterval(60)
        {
            print("Reuse existing sensor infos")
            return
        }

        guard let smId = systemInformation?.sm_id else {
            throw EnergyManagerClientError.systemInformationNotFound
        }

        sensorInfos = try await solarManagerApi.getV1InfoSensors(
            solarManagerId: smId
        )
        sensorInfosUpdatedAt = Date()
    }

    private func getIsAnyCarCharing(streamSensors: DataStreamV3Response?)
        -> Bool
    {
        guard let streamSensors = streamSensors else { return false }
        guard let sensorInfos = sensorInfos else { return false }

        let chargingSensorIds = getCharingStationSensorIds()

        let charingPower = streamSensors.devices
            .filter { chargingSensorIds.contains($0._id) }
            .map { $0.power ?? 0 }
            .reduce(0, +)

        return charingPower > 0
    }

    private func getCharingStationSensorIds() -> [String] {
        return
            sensorInfos?.filter { $0.isCarCharging() }.map { $0._id } ?? []
    }

    private func getHeatpumpSensorIds() -> [String] {
        return sensorInfos?.filter { $0.isHeatpump() }.map { $0._id } ?? []
    }

    private func getBoilerSensorIds() -> [String] {
        return sensorInfos?.filter { $0.isBoiler() }.map { $0._id } ?? []
    }

    /// Aggregate `totalConsumption` over a list of sensor IDs for the
    /// given period. Used by the per-category statistics fetchers
    /// (charging stations, heat pumps, boilers).
    private func fetchSensorTotalsBy(
        ids: [String], period: Period
    ) async throws -> Double {
        try await ensureLoggedIn()
        try await ensureSmId()
        try await ensureSensorInfosAreCurrent()

        var total: Double = 0
        for sensorId in ids {
            let data = try? await solarManagerApi.getV1ConsumptionSensor(
                sensorId: sensorId,
                period: period
            )
            if let data {
                total += data.totalConsumption
            }
        }
        return total
    }

    /// Same aggregate as `fetchSensorTotalsBy(ids:period:)` but for an
    /// arbitrary range, summing the per-interval `iWh` of the device data
    /// endpoint. `/v1/consumption/sensor` only knows "day / week / month
    /// ending now", so this is the only way to put a number next to a chart
    /// the user has scrolled back in time.
    ///
    /// Returns `nil` for ranges longer than a year: sampling those would mean
    /// dozens of requests per device for a single figure.
    private func fetchSensorTotalsBy(
        ids: [String], from: Date, to: Date
    ) async throws -> Double? {
        guard !ids.isEmpty else { return 0 }
        guard let plan = DeviceRangeSamplingPlan(from: from, to: to) else {
            return nil
        }

        try await ensureLoggedIn()
        try await ensureSmId()
        try await ensureSensorInfosAreCurrent()

        var total: Double = 0
        for sensorId in ids {
            for chunk in plan.chunks {
                let data = try? await solarManagerApi.getV3DeviceDataRange(
                    device: sensorId,
                    from: chunk.start,
                    to: chunk.end,
                    interval: plan.interval
                )
                total += data?.data.reduce(0) { $0 + $1.iWh } ?? 0
            }
        }
        return total
    }

    private func mapDevice(
        _ sensorInfo: SensorInfosV1Response,
        _ streamInfo: DataStreamV3Device?
    ) -> Device {
        return Device.init(
            id: sensorInfo._id,
            deviceType: Device.mapStringToDeviceType(
                stringValue: sensorInfo.type
            ),
            name: sensorInfo.getSensorName(),

            priority: sensorInfo.priority,
            currentPowerInWatts: Int(streamInfo?.power ?? 0),
            color: sensorInfo.tag?.color,
            signal: sensorInfo.signal,
            hasError: sensorInfo.hasErrors(),
            batteryInfo: sensorInfo.isBattery()
                ? mapBatteryInfo(battery: sensorInfo.data)
                : nil
        )
    }

    private func mapBatteryInfo(battery: SensorInfosV1Data?) -> BatteryInfo? {
        guard let battery = battery else {
            return nil
        }

        let optimization = battery.batteryOptimization

        return BatteryInfo(
            favorite: battery.favorite ?? false,
            maxDischargePower: Int(
                battery.maxDischargePower
                    ?? 1000
            ),
            maxChargePower: Int(battery.maxChargePower ?? 1000),
            batteryCapacityKwh: battery.batteryCapacity ?? 5,
            modeInfo: BatteryModeInfo(
                batteryChargingMode:
                    BatteryChargingMode
                    .from(battery.batteryChargingMode),
                batteryMode:
                    BatteryMode
                    .from(battery.batteryMode),
                batteryManualMode:
                    BatteryManualMode
                    .from(battery.batteryManualMode ?? 0),

                // Manual
                upperSocLimit: Int(battery.upperSocLimit ?? 95),
                lowerSocLimit: Int(battery.lowerSocLimit ?? 15),

                // Eco
                dischargeSocLimit: Int(battery.dischargeSocLimit ?? 30),
                chargingSocLimit: Int(battery.chargingSocLimit ?? 100),
                morningSocLimit: Int(battery.morningSocLimit ?? 80),

                // Peak shaving
                peakShavingSocDischargeLimit: Int(
                    battery
                        .peakShavingSocDischargeLimit
                        ?? 10
                ),
                peakShavingSocMaxLimit: Int(battery.peakShavingSocMaxLimit ?? 40),
                peakShavingMaxGridPower: Int(battery.peakShavingMaxGridPower ?? 0),
                peakShavingRechargePower: Int(battery.peakShavingRechargePower ?? 0),

                // Tariff optimized
                tariff: BatteryTariffSettings(
                    priceMode: optimization?.tariffPriceMode,
                    priceLimit: battery.tariffPriceLimit,
                    priceLimitSocMin: optimization?.tariffPriceLimitSocMin.map { Int($0) },
                    priceLimitSocMax: battery.tariffPriceLimitSocMax.map { Int($0) },
                    priceLimitForecast: battery.tariffPriceLimitForecast,
                    absoluteChargeLimit: optimization?.tariffAbsoluteChargeLimit,
                    absoluteDischargeLimit: optimization?.tariffAbsoluteDischargeLimit,
                    percentageChargeLimit: optimization?.tariffPercentageChargeLimit,
                    percentageDischargeLimit: optimization?.tariffPercentageDischargeLimit,
                    offsetChargeLimit: optimization?.tariffOffsetChargeLimit,
                    offsetDischargeLimit: optimization?.tariffOffsetDischargeLimit,
                    dischargeSocLimit: optimization?.tariffDischargeSocLimit.map { Int($0) }
                ),

                // Standard
                standardStandaloneAllowed: battery.standardStandaloneAllowed
                    ?? false,
                standardLowerSocLimit: Int(battery.standardLowerSocLimit ?? 10),
                standardUpperSocLimit: Int(battery.standardUpperSocLimit ?? 90),

                // Aria
                ariaLowerSocLimit: Int(optimization?.mpcLowerSocLimit ?? 10),
                ariaUpperSocLimit: Int(optimization?.mpcUpperSocLimit ?? 90),
                ariaChargingFromGrid: optimization?.mpcChargingFromGrid ?? false,

                powerCharge: Int(battery.powerCharge ?? 0),
                powerDischarge: Int(battery.powerDischarge ?? 0)
            )
        )
    }

    private func mapCars(streamSensorInfos: DataStreamV3Response?) -> [Car] {
        guard let sensorInfos = sensorInfos else {
            return []
        }

        let localIsoDateFormatter = ISO8601DateFormatter()
        localIsoDateFormatter.timeZone = TimeZone.current
        localIsoDateFormatter.formatOptions = [
            .withFullDate,
            .withTime,
            .withDashSeparatorInDate,
            .withColonSeparatorInTime,
        ]

        return
            sensorInfos
            .filter { (sensor: SensorInfosV1Response) -> Bool in sensor.isCar()
            }
            .map { sensorInfo -> Car in
                let streamInfo = streamSensorInfos?.deviceById(sensorInfo._id)
                let dateString: String = streamInfo?.updatedAt ?? ""
                let lastUpdate =
                    streamInfo?.updatedAt != nil
                    ? localIsoDateFormatter.date(from: dateString)
                    : nil

                return Car.init(
                    id: sensorInfo._id,
                    name: sensorInfo.getSensorName(),
                    priority: sensorInfo.priority,
                    batteryPercent: sensorInfo.soc,
                    batteryCapacity: sensorInfo.data?.batteryCapacity,
                    remainingDistance: streamInfo?.remainingRange.map { Int($0) },
                    lastUpdate: lastUpdate,
                    signal: sensorInfo.signal,
                    currentPowerInWatts: Int(
                        streamInfo?.power ?? 0
                    ),
                    hasError: sensorInfo.hasErrors()
                )
            }
    }

    private func doLogin(email: String, password: String) async -> Bool {
        do {
            let loginSuccess = try await solarManagerApi.login(
                email: email,
                password: password
            )

            KeychainHelper
                .saveCredentials(username: email, password: password)

            self.expireAt = Date().addingTimeInterval(
                TimeInterval(loginSuccess.expiresIn)
            )
            self.systemInformation = nil

            if let expireAt = expireAt {
                print("Login succeeded. Token will expire at \(expireAt)")
            }

            return true
        } catch {
            print("Login failed!")
            return false
        }
    }

    private func getCumSumPerLocalStartOfDay(data: [ForecastItemV3Response])
        -> [Date: ForecastItem?]
    {
        var dailyKWh: [Date: ForecastItem] = [:]
        let calendar = Calendar.current

        for solarData in data {
            guard let timeStamp = solarData.timeStamp else {
                continue
            }
            let startOfDay = calendar.startOfDay(for: timeStamp)

            let minKWh = solarData.pWmin / 1000 / 4
            let maxKWh = solarData.pWmax / 1000 / 4
            let expectedKWh = solarData.pW / 1000 / 4

            if let existingForecast = dailyKWh[startOfDay] {
                dailyKWh[startOfDay] = ForecastItem(
                    min: existingForecast.min + minKWh,
                    max: existingForecast.max + maxKWh,
                    expected: existingForecast.expected + expectedKWh
                )
            } else {
                dailyKWh[startOfDay] = ForecastItem(
                    min: minKWh,
                    max: maxKWh,
                    expected: expectedKWh
                )
            }
        }

        return dailyKWh
    }

    func parseSolarManagerDateTime(_ solarManagerDateTime: String?) -> Date? {
        guard let dateTime = solarManagerDateTime else {
            return nil
        }

        let dateFormatter = DateFormatter()
        dateFormatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
        dateFormatter.locale = Locale(identifier: "en_US_POSIX")  // Ensures the formatter correctly interprets the 'Z' as UTC.
        dateFormatter.timeZone = TimeZone(secondsFromGMT: 0)  // Explicitly set to UTC if 'Z' should be treated as UTC, which is common.

        return dateFormatter.date(from: dateTime)
    }

    private func handleOnTokenExpired() async -> Bool {
        // Case 1: we're being called from *within* the login task itself
        // (performLogin's refresh call surfaced a 401). Awaiting the login
        // task here would wait for ourselves → deadlock. Returning false lets
        // the 401 propagate as a normal error so performLogin() can fall
        // through to credential login or throw loginFailed.
        if SolarManager.isInsideLoginTask {
            print("🔑 Token-expired fired from inside the login task; returning false to avoid self-deadlock.")
            return false
        }

        // Case 2: an unrelated request raced with an in-flight login. Wait
        // for that login to finish and report its success — the request will
        // then be retried with the fresh token instead of failing outright.
        if let existingLogin = activeLoginTask {
            print("🔑 Login already in progress; awaiting its completion before retrying the request.")
            do {
                try await existingLogin.value
                return true
            } catch {
                return false
            }
        }

        // Case 3: a refresh is already in progress. Await its result rather
        // than kicking off a competing refresh (which would invalidate the
        // other's token on the server).
        if let existingRefresh = activeRefreshTask {
            print("🔑 Token refresh already in progress; awaiting its result.")
            return await existingRefresh.value
        }

        let task = Task<Bool, Never> { @MainActor in
            print("🔑 Token expired. Attempting to refresh or re-login...")
            self.expireAt = nil

            do {
                try await ensureLoggedIn()
                print("🟢🔑 Successfully recovered from token expiration.")
                return true
            } catch {
                print("🔴🔑 Failed to recover from token expiration: \(error)")
                return false
            }
        }

        activeRefreshTask = task
        let result = await task.value
        activeRefreshTask = nil
        return result
    }

}
