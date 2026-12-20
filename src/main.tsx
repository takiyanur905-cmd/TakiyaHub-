import React from "react";
import ReactDOM from "react-dom/client";
import { createClient } from "@supabase/supabase-js";
import "./styles.css";

type Role = "customer" | "seller" | "super_admin" | "finance_admin" | "content_admin" | "seller_admin" | "support_admin" | "analyst";
const supabaseUrl = import.meta.env.VITE_SUPABASE_URL as string | undefined;
const supabaseAnonKey = import.meta.env.VITE_SUPABASE_ANON_KEY as string | undefined;
const supabase = supabaseUrl && supabaseAnonKey ? createClient(supabaseUrl, supabaseAnonKey) : null;

const features = [
  "Advertising Revenue","Digital Products Marketplace","Affiliate Marketing","Sponsored Promotion",
  "Service Marketplace","Classifieds","Business Directory","Job Marketplace","Online Courses",
  "Premium Membership","SaaS Tools","Event Tickets","Appointment Booking","Physical Products",
  "Hosting & Domain Reseller","Print-on-Demand","Lead Generation","Paid Newsletter"
];

function App() {
  const [userEmail, setUserEmail] = React.useState<string | null>(null);
  const [roles, setRoles] = React.useState<Role[]>([]);
  const [loading, setLoading] = React.useState(Boolean(supabase));
  const [notice, setNotice] = React.useState("Connect Supabase environment variables to enable account access.");
  const [section, setSection] = React.useState("Overview");

  React.useEffect(() => {
    if (!supabase) return;
    let alive = true;
    const load = async () => {
      const { data: { session } } = await supabase.auth.getSession();
      if (!alive) return;
      if (!session?.user) { setLoading(false); setNotice("Sign in to open your personal dashboard."); return; }
      setUserEmail(session.user.email ?? null);
      const { data, error } = await supabase.from("user_roles").select("role").eq("user_id", session.user.id);
      if (!alive) return;
      if (error) setNotice("Signed in. Role lookup is waiting for the secure account-role API.");
      else setRoles((data ?? []).map((r: {role: Role}) => r.role));
      setLoading(false);
    };
    void load();
    const { data: listener } = supabase.auth.onAuthStateChange(() => { void load(); });
    return () => { alive = false; listener.subscription.unsubscribe(); };
  }, []);

  const adminRoles: Role[] = ["super_admin","finance_admin","content_admin","seller_admin","support_admin","analyst"];
  const isAdmin = roles.some((r) => adminRoles.includes(r));
  const isSeller = roles.includes("seller");
  const nav = isAdmin
    ? ["Overview","18 Income Features","Users & Sellers","Listings & Moderation","Orders & Payments","Commissions & Ledger","Refunds & Payouts","Reports","Audit & Security"]
    : isSeller
      ? ["Overview","My Listings","Orders","Courses & Events","Appointments","Earnings & Commissions","Payout Requests","Store Settings"]
      : ["Overview","Explore Marketplace","My Orders","Digital Products","Memberships","Tickets & Bookings","Support","Profile & Security"];

  return <div className="app-shell">
    <aside className="sidebar">
      <div className="brand"><span className="brand-mark">T</span><span>TakiyaHub<small>LEGAL INCOME PLATFORM</small></span></div>
      <div className="account">{userEmail ? <><small>Signed in as</small><strong>{userEmail}</strong></> : <><small>Workspace</small><strong>Preview mode</strong></>}</div>
      <nav aria-label="Main navigation">{nav.map((item) => <button className={section === item ? "nav-item active" : "nav-item"} key={item} onClick={() => setSection(item)}>{item}</button>)}</nav>
      <div className="sidebar-foot">Secure workspace · Bangladesh</div>
    </aside>
    <main className="main">
      <header className="topbar"><div><span className="eyebrow">TAKIYAHUB WORKSPACE</span><h1>{section}</h1></div><span className="status">{loading ? "Connecting…" : userEmail ? "Account connected" : "Preview"}</span></header>
      {!supabase && <div className="notice">{notice} Add <code>VITE_SUPABASE_URL</code> and <code>VITE_SUPABASE_ANON_KEY</code> in the deployment environment. Never put a service-role key in frontend variables.</div>}
      {supabase && !userEmail && !loading && <div className="notice">{notice} Authentication UI and recovery flow are part of the next integration batch.</div>}
      {userEmail && <div className="notice">{notice}</div>}
      <section className="welcome"><div><span className="eyebrow">ONE PLATFORM · 18 REVENUE STREAMS</span><h2>Build, manage and grow<br/>your legal income.</h2><p>One secure place for customers, sellers and administrators.</p></div><div className="welcome-stat"><strong>18</strong><span>approved income features</span></div></section>
      <section className="metric-grid">
        <article className="metric"><span>Income features</span><strong>18</strong><small>Approved platform scope</small></article>
        <article className="metric"><span>Database foundation</span><strong>In progress</strong><small>Core and domain migrations drafted</small></article>
        <article className="metric"><span>Payment activation</span><strong>Not enabled</strong><small>Requires verified provider and approval</small></article>
      </section>
      <section className="panel"><div className="panel-head"><div><span className="eyebrow">PLATFORM CATALOG</span><h2>18 income features</h2></div><span className="muted">Feature availability is controlled by Admin</span></div><div className="feature-grid">{features.map((feature, i) => <div className="feature" key={feature}><span className="feature-no">{String(i+1).padStart(2,"0")}</span><strong>{feature}</strong><span className="feature-state">Planned</span></div>)}</div></section>
      <section className="panel next-panel"><div><span className="eyebrow">NEXT DELIVERY</span><h2>{isAdmin ? "Administration & controls" : isSeller ? "Seller workspace" : "Customer workspace"}</h2><p>{isAdmin ? "Moderation, payment review, accounting, payouts, reports and audit history." : isSeller ? "Manage listings, fulfil orders, review statements and request payouts." : "Discover products and services, track orders and manage digital purchases."}</p></div><span className="tag">Role-based access</span></section>
      <footer> TakiyaHub · Private beta foundation · Financial actions remain disabled until server-side controls are verified.</footer>
    </main>
  </div>;
}

ReactDOM.createRoot(document.getElementById("root")!).render(<React.StrictMode><App /></React.StrictMode>);