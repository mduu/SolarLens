struct ControlBatteryV2Request: Codable {

    /// minimum: 0, maximum: 6
    var batteryMode: Int
    
    /// minimum: 0, maximum: 2
    var batteryManualMode: Int?
    
    /// default: 95, minimum: 0, maximum: 100
    var upperSocLimit: Int?

    /// default: 15, minimum: 0, maximum: 100
    var lowerSocLimit: Int?
    
    // minimum: 0
    var powerCharge: Int?
    
    /// minimum: 0
    var powerDischarge: Int?
    
    /// default: 80, minimum: 0, maximum: 100
    var dischargeSocLimit: Int?
    
    /// default: 100, minimum: 0, maximum: 100
    var chargingSocLimit: Int?
    
    /// default: 80, minimum: 0, maximum: 100
    var morningSocLimit: Int?
    
    /// default: 10, minimum: 0, maximum: 100
    var peakShavingSocDischargeLimit: Int?
    
    /// default: 40, minimum: 0, maximum: 100
    var peakShavingSocMaxLimit: Int?
    
    /// default: 0, minimum: 0
    var peakShavingMaxGridPower: Int?
    
    /// default: 0, minimum: 0
    var peakShavingRechargePower: Int?
    
    var tariffPriceLimit: Double?
    
    /// minimum: 0, maximum: 100
    var tariffPriceLimitSocMax: Int?
    
    var tariffPriceLimitForecast: Bool?

    /// minimum: 0, maximum: 100
    var tariffPriceLimitSocMin: Int?

    /// 0, 1 or 2; the API does not document their meaning
    var tariffPriceMode: Int?

    var tariffAbsoluteChargeLimit: Double?

    var tariffAbsoluteDischargeLimit: Double?

    /// minimum: 0, maximum: 100
    var tariffPercentageChargeLimit: Double?

    /// minimum: 0, maximum: 100
    var tariffPercentageDischargeLimit: Double?

    var tariffOffsetChargeLimit: Double?

    var tariffOffsetDischargeLimit: Double?

    /// minimum: 0, maximum: 100
    var tariffDischargeSocLimit: Int?
    
    /// default: false
    var standardStandaloneAllowed: Bool?
    
    /// default: 10, minimum: 0, maximum: 100
    var standardLowerSocLimit: Int?
    
    /// default: 90, minimum: 0, maximum: 100
    var standardUpperSocLimit: Int?

    /// Aria: minimum discharge limit, must be lower than `mpcUpperSocLimit`
    var mpcLowerSocLimit: Int?

    /// Aria: maximum charge limit
    var mpcUpperSocLimit: Int?

    /// Aria: allow charging the battery from the grid
    var mpcChargingFromGrid: Bool?
}
