// Public settings for the hosted app. Both values are safe to publish: access to data is
// controlled by the row level security rules in supabase/schema.sql, not by keeping these secret.
// Never put the service_role key here.
window.GT_CONFIG = {
  supabaseUrl: "",
  supabaseAnonKey: ""
};
