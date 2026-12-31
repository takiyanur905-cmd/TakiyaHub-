// Public browser configuration only. Publishable key is intended for browser use.
// Never place a Supabase service_role or secret key here.
window.TAKIYAHUB_CONFIG = {
  supabaseUrl: "https://sgtxegownblxckdxlmbs.supabase.co",
  supabaseAnonKey: "sb_publishable_w10iJLzR4kHHfijGYakpew_sQnaa9u_",
  // Fail closed until hosted Storage + Edge Function release gates pass.
  digitalFileUploadEnabled: false,
  // Enable only after PortPos merchant approval, credentials, live schema and IPN verification.
  portposCheckoutEnabled: false,
  // Disabled until Production backup, security, scanner and release gates are approved.
  manualPaymentEnabled: false,
  manualPaymentBusinessAccountsVerified: false,
  manualPaymentNumbers: { bkash: "", nagad: "" }
};
