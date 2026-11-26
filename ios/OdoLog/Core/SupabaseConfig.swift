import Foundation

/// Same Supabase project as the OdoLog web app. The publishable (anon) key is
/// safe to ship in a client; row-level security scopes every query to the user.
enum SupabaseConfig {
    static let url = URL(string: "https://ejkvfravxfaezegnoklb.supabase.co")!
    static let publishableKey = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImVqa3ZmcmF2eGZhZXplZ25va2xiIiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODIzNzgxMDAsImV4cCI6MjA5Nzk1NDEwMH0.z6utEIQ2hUTpWAOaVs9qg3zgDF6SEtIfkI_-X7pc8FI"
}
