import ShadowAI

public enum InsightConsent {
  /// Asked before the first question to a provider and held per provider host, as every ShadowAI consent is.
  public static let call = AIConsentRequirement(dataClass: "accrue.insight", disclosure: "accrue-insight/v1")
}
