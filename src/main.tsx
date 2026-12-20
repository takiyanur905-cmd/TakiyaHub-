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
  const [authMode, setAuthMode] = React.useState<"login" | "signup" | "forgot" | "update">("login");
  const [authEmail, setAuthEmail] = React.useState("");
  const [authPassword, setAuthPassword] = React.useState("");
  const [displayName, setDisplayName] = React.useState("");
  const [authBusy, setAuthBusy] = React.useState(false);
  const [authNotice, setAuthNotice] = React.useState("");
  const [sellerBusinessName, setSellerBusinessName] = React.useState("");
  const [sellerApplicationStatus, setSellerApplicationStatus] = React.useState<string | null>(null);
  const [sellerApplicationBusy, setSellerApplicationBusy] = React.useState(false);
  const [sellerApplicationNotice, setSellerApplicationNotice] = React.useState("");
  const [sellerQueue, setSellerQueue] = React.useState<Array<{user_id:string;business_name:string;display_name:string|null;phone:string|null;verification_status:string;submitted_at:string}>>([]);
  const [sellerQueueNotice, setSellerQueueNotice] = React.useState("");
  const [sellerQueueBusy, setSellerQueueBusy] = React.useState<string | null>(null);
  const [adminUsers, setAdminUsers] = React.useState<Array<{user_id:string;display_name:string|null;phone:string|null;created_at:string;roles:string[];seller_status:string|null}>>([]);
  const [adminUserSearch, setAdminUserSearch] = React.useState("");
  const [adminUserOffset, setAdminUserOffset] = React.useState(0);
  const [adminUsersNotice, setAdminUsersNotice] = React.useState("");
  const [adminUsersBusy, setAdminUsersBusy] = React.useState(false);
  const [roleChoice, setRoleChoice] = React.useState<Role>("seller");
  const [profileName, setProfileName] = React.useState("");
  const [profilePhone, setProfilePhone] = React.useState("");
  const [profileNotice, setProfileNotice] = React.useState("");
  const [profileBusy, setProfileBusy] = React.useState(false);
  const [serviceTitle, setServiceTitle] = React.useState("");
  const [serviceDescription, setServiceDescription] = React.useState("");
  const [servicePrice, setServicePrice] = React.useState("");
  const [serviceDeliveryDays, setServiceDeliveryDays] = React.useState("3");
  const [serviceBusy, setServiceBusy] = React.useState(false);
  const [serviceNotice, setServiceNotice] = React.useState("");
  const [serviceListings, setServiceListings] = React.useState<Array<{id:string;title:string;price_paisa:number;status:string;created_at:string}>>([]);
  const [digitalProductTitle,setDigitalProductTitle]=React.useState("");
  const [digitalProductDescription,setDigitalProductDescription]=React.useState("");
  const [digitalProductPrice,setDigitalProductPrice]=React.useState("");
  const [digitalProductFile,setDigitalProductFile]=React.useState<File|null>(null);
  const [digitalProductBusy,setDigitalProductBusy]=React.useState(false);
  const [digitalProductNotice,setDigitalProductNotice]=React.useState("");
  const [digitalProductDraftId,setDigitalProductDraftId]=React.useState<string|null>(null);
  const [sellerDigitalProducts,setSellerDigitalProducts]=React.useState<Array<{id:string;title:string;price_paisa:number;status:string;created_at:string}>>([]);
  const [digitalCatalog,setDigitalCatalog]=React.useState<Array<{id:string;title:string;description:string|null;price_paisa:number;seller_id:string;version:number;created_at:string}>>([]);
  const [digitalCheckoutBusy,setDigitalCheckoutBusy]=React.useState<string|null>(null);
  const [digitalCheckoutNotice,setDigitalCheckoutNotice]=React.useState("");
  const [digitalPayment,setDigitalPayment]=React.useState<{order_id:string;payment_id:string;amount_paisa:number}|null>(null);
  const [digitalPaymentMethod,setDigitalPaymentMethod]=React.useState<"bkash"|"rocket"|"nagad">("bkash");
  const [digitalTransactionId,setDigitalTransactionId]=React.useState("");
  const [digitalPaymentBusy,setDigitalPaymentBusy]=React.useState(false);


  const [customerOrders, setCustomerOrders] = React.useState<Array<{id:string;order_number:string;feature_key:string;status:string;total_paisa:number;currency:string;created_at:string}>>([]);
  const [digitalDeliveries,setDigitalDeliveries]=React.useState<Array<{id:string;order_id:string;product_id:string;download_count:number;download_limit:number;expires_at:string|null;created_at:string}>>([]);
  const [digitalDownloadNotice,setDigitalDownloadNotice]=React.useState("");
  const [digitalDownloadBusy,setDigitalDownloadBusy]=React.useState<string|null>(null);
  const [sellerOrders, setSellerOrders] = React.useState<Array<{id:string;order_number:string;feature_key:string;status:string;total_paisa:number;created_at:string;metadata:Record<string,unknown>}>>([]);
  const [sellerDeliveryBusy,setSellerDeliveryBusy]=React.useState<string|null>(null);
  const [sellerStatement,setSellerStatement]=React.useState<{totals?:{pending_paisa?:number;approved_gross_paisa?:number;approved_adjustments_paisa?:number;paid_commission_paisa?:number;payout_reserved_paisa?:number;payout_paid_paisa?:number;available_paisa?:number};items?:Array<{commission_id:string;order_id:string;amount_paisa:number;adjustments_paisa:number;net_paisa:number;status:string;created_at:string}>}|null>(null);
  const [sellerStatementNotice,setSellerStatementNotice]=React.useState("");
  const [affiliateStatement,setAffiliateStatement]=React.useState<{totals?:{approved_gross_paisa?:number;adjustments_paisa?:number;net_approved_paisa?:number;reversed_gross_paisa?:number};items?:Array<{commission_id:string;order_id:string;amount_paisa:number;adjustments_paisa:number;net_paisa:number;status:string;created_at:string}>}|null>(null);
  const [affiliateStatementNotice,setAffiliateStatementNotice]=React.useState("");
  const [ordersNotice, setOrdersNotice] = React.useState("");
  const [financeSummary, setFinanceSummary] = React.useState<{
    payments?: {submitted_count?:number;approved_total_paisa?:number};
    refunds?: {open_count?:number;completed_total_paisa?:number};
    commissions?: {pending_count?:number;approved_gross_paisa?:number;adjustments_paisa?:number;approved_net_paisa?:number;paid_total_paisa?:number};
    payouts?: {open_count?:number;paid_total_paisa?:number};
    commission_mismatches?:number; unbalanced_journals?:number;
  } | null>(null);
  const [financeSummaryNotice, setFinanceSummaryNotice] = React.useState("");
  const [affiliateReconciliation,setAffiliateReconciliation]=React.useState<{commission_count?:number;approved_gross_paisa?:number;adjustments_paisa?:number;net_payable_paisa?:number;unmatched_converted_clicks?:number}|null>(null);
  const [affiliateReconciliationNotice,setAffiliateReconciliationNotice]=React.useState("");
  const [campaignReconciliation,setCampaignReconciliation]=React.useState<{paid_advertising_paisa?:number;paid_sponsored_paisa?:number;campaign_payment_count?:number;posted_campaign_journals?:number;missing_campaign_journals?:number}|null>(null);
  const [campaignReconciliationNotice,setCampaignReconciliationNotice]=React.useState("");
  const [adminPayments, setAdminPayments] = React.useState<Array<{id:string;order_id:string;provider:string;provider_reference:string|null;amount_paisa:number;status:string;evidence_submitted:boolean;created_at:string}>>([]);
  const [adminRefunds, setAdminRefunds] = React.useState<Array<{id:string;payment_id:string;amount_paisa:number;reason:string;status:string;created_at:string}>>([]);
  const [adminPayouts, setAdminPayouts] = React.useState<Array<{id:string;seller_id:string;amount_paisa:number;method:string;destination_masked:string;status:string;requested_at:string}>>([]);
  const [adminOrders, setAdminOrders] = React.useState<Array<{id:string;order_number:string;feature_key:string;status:string;total_paisa:number;currency:string;created_at:string}>>([]);
  const [adminQueuesNotice, setAdminQueuesNotice] = React.useState("");
  const [adminDecisionReason, setAdminDecisionReason] = React.useState("");
  const [adminPaymentReceiptVerified,setAdminPaymentReceiptVerified]=React.useState(false);
  const [adminPayoutProof, setAdminPayoutProof] = React.useState("");
  const [adminRefundProviderReference,setAdminRefundProviderReference]=React.useState("");
  const [adminRefundProof,setAdminRefundProof]=React.useState("");
  const [adminDecisionBusy, setAdminDecisionBusy] = React.useState<string|null>(null);
  const [adminModerationTable,setAdminModerationTable]=React.useState("digital_products");
  const [adminModerationRows,setAdminModerationRows]=React.useState<Array<{id:string;status:string;created_at:string;title?:string;price_paisa?:number;seller_id?:string}>>([]);
  const [adminModerationNotice,setAdminModerationNotice]=React.useState("");
  const [affiliateProgramQueue,setAffiliateProgramQueue]=React.useState<Array<{id:string;owner_id:string;merchant_name:string;program_name:string;destination_url:string;commission_bps:number;status:string;created_at:string}>>([]);
  const [affiliateProgramNotice,setAffiliateProgramNotice]=React.useState("");
  const [campaignType,setCampaignType]=React.useState<"advertising"|"sponsored_promotion">("advertising");
  const [campaignTitle,setCampaignTitle]=React.useState("");
  const [campaignAdvertiser,setCampaignAdvertiser]=React.useState("");
  const [campaignPlacement,setCampaignPlacement]=React.useState("");
  const [campaignAmount,setCampaignAmount]=React.useState("");
  const [campaignPayment,setCampaignPayment]=React.useState<{campaign_type:"advertising"|"sponsored_promotion";campaign_id:string;payment_id:string;amount_paisa:number}|null>(null);
  const [campaignProviderReference,setCampaignProviderReference]=React.useState("");
  const [campaignPaymentMethod,setCampaignPaymentMethod]=React.useState<"bkash"|"rocket"|"nagad">("bkash");
  const [campaignNotice,setCampaignNotice]=React.useState("");
  const [campaignBusy,setCampaignBusy]=React.useState(false);
  const [paidCampaignQueue,setPaidCampaignQueue]=React.useState<Array<{campaign_type:"advertising"|"sponsored_promotion";campaign_id:string;owner_id:string;title:string;amount_paisa:number;payment_status:string;review_status:string;starts_at:string|null;ends_at:string|null;created_at:string}>>([]);
  const [paidCampaignNotice,setPaidCampaignNotice]=React.useState("");
  const [financeSummaryBusy, setFinanceSummaryBusy] = React.useState(false);
  const [recentAuditLogs, setRecentAuditLogs] = React.useState<Array<{id:number;action:string;entity_type:string;entity_id:string|null;created_at:string}>>([]);
  const [auditLogsNotice, setAuditLogsNotice] = React.useState("");

  React.useEffect(() => {
    if (!supabase) return;
    let alive = true;
    const load = async () => {
      const { data: { session } } = await supabase.auth.getSession();
      if (!alive) return;
      if (!session?.user) { setLoading(false); setNotice("Sign in to open your personal dashboard."); return; }
      setUserEmail(session.user.email ?? null);
      setNotice("");
      const {data: affiliateData,error: affiliateError}=await supabase.rpc("affiliate_commission_statement");
      if(alive){
        if(affiliateError) setAffiliateStatementNotice("Affiliate earnings are not available until migration 0017 is applied.");
        else setAffiliateStatement(affiliateData as typeof affiliateStatement);
      }
      const { data, error } = await supabase.rpc("current_user_roles");
      if (!alive) return;
      const loadedRoles = error ? [] : (data ?? []) as Role[];
      if (error) setNotice("Signed in. Secure role lookup is not available until the latest database migration is applied.");
      else {
        setRoles(loadedRoles);
        if (loadedRoles.some((role) => role === "super_admin" || role === "seller_admin")) {
          const { data: queue, error: queueError } = await supabase.rpc("admin_list_seller_applications", {
            p_status: "pending", p_limit: 50, p_offset: 0
          });
          if (alive) {
            if (queueError) setSellerQueueNotice("Seller review queue is not available. Apply the latest database migrations.");
            else setSellerQueue((queue ?? []) as typeof sellerQueue);
          }
        }
      }
      const { data: profile } = await supabase.from("profiles").select("display_name,phone").eq("id",session.user.id).maybeSingle();
      if (alive && profile) {
        setProfileName(profile.display_name ?? "");
        setProfilePhone(profile.phone ?? "");
      }
      if (loadedRoles.includes("customer")) {
        const {data:catalog,error:catalogError}=await supabase.rpc("list_published_digital_products");
        if(alive){
          if(catalogError) setDigitalCheckoutNotice("Digital product catalog is unavailable until the latest database migrations are applied.");
          else setDigitalCatalog((catalog??[]) as typeof digitalCatalog);
        }
        const { data: orders, error: ordersError } = await supabase.from("orders")
          .select("id,order_number,feature_key,status,total_paisa,currency,created_at")
          .eq("customer_id",session.user.id).order("created_at",{ascending:false}).limit(50);
        if (alive) {
          if (ordersError) setOrdersNotice("Customer orders could not be loaded.");
          else setCustomerOrders((orders ?? []) as typeof customerOrders);
        }
        const {data: deliveries,error: deliveriesError}=await supabase.from("digital_product_deliveries")
          .select("id,order_id,product_id,download_count,download_limit,expires_at,created_at")
          .eq("customer_id",session.user.id).order("created_at",{ascending:false}).limit(50);
        if(alive){
          if(deliveriesError) setDigitalDownloadNotice("Digital downloads are unavailable for this account yet.");
          else setDigitalDeliveries((deliveries??[]) as typeof digitalDeliveries);
        }
      }
      if (loadedRoles.includes("seller")) {
        const {data: statement,error: statementError}=await supabase.rpc("seller_commission_statement");
        if(alive){
          if(statementError) setSellerStatementNotice("Commission statement unavailable. Apply migration 0016 and check seller permissions.");
          else setSellerStatement(statement as typeof sellerStatement);
        }
        const { data: orders, error: ordersError } = await supabase.from("orders")
          .select("id,order_number,feature_key,status,total_paisa,created_at,metadata")
          .eq("seller_id",session.user.id).order("created_at",{ascending:false}).limit(50);
        if (alive) {
          if (ordersError) setOrdersNotice("Seller orders could not be loaded.");
          else setSellerOrders((orders ?? []) as typeof sellerOrders);
        }
        const { data: listings } = await supabase.from("service_listings")
          .select("id,title,price_paisa,status,created_at").eq("seller_id",session.user.id)
          .order("created_at",{ascending:false}).limit(50);
        if (alive) setServiceListings((listings ?? []) as typeof serviceListings);
      }
      if (loadedRoles.some((role) => ["super_admin","support_admin","seller_admin"].includes(role))) {
        const { data: users, error: usersError } = await supabase.rpc("admin_list_users", {
          p_search: null, p_limit: 50, p_offset: 0
        });
        if (alive) {
          if (usersError) setAdminUsersNotice("User directory unavailable. Check the admin permissions and database migrations.");
          else setAdminUsers((users ?? []) as typeof adminUsers);
        }
      }
      if (loadedRoles.some((role) => ["super_admin","finance_admin","analyst"].includes(role))) {
        if (alive) setFinanceSummaryBusy(true);
        const { data: summary, error: summaryError } = await supabase.rpc("admin_finance_reconciliation");
        const {data: affiliateSummary,error: affiliateSummaryError}=await supabase.rpc("admin_affiliate_reconciliation");
        const {data: campaignSummary,error: campaignSummaryError}=await supabase.rpc("admin_campaign_reconciliation");
        if(alive){
          if(campaignSummaryError) setCampaignReconciliationNotice("Campaign revenue reconciliation is unavailable. Apply migration 0019 and check finance permissions.");
          else setCampaignReconciliation(campaignSummary as typeof campaignReconciliation);
        }
        if(alive){
          if(affiliateSummaryError) setAffiliateReconciliationNotice("Affiliate reconciliation is unavailable. Apply migration 0017 and check finance permissions.");
          else setAffiliateReconciliation(affiliateSummary as typeof affiliateReconciliation);
        }
        if (alive) {
          if (summaryError) setFinanceSummaryNotice("Finance reconciliation is unavailable. Apply the latest finance migration and check administrator permissions.");
          else setFinanceSummary(summary as typeof financeSummary);
          setFinanceSummaryBusy(false);
        }
      }
      if (loadedRoles.some((role) => ["super_admin","finance_admin"].includes(role))) {
        const [paymentsResult,refundsResult,payoutsResult] = await Promise.all([
          supabase.from("payments").select("id,order_id,provider,provider_reference,amount_paisa,status,evidence_uri,created_at").eq("status","submitted").order("created_at",{ascending:true}).limit(100),
          supabase.from("refunds").select("id,payment_id,amount_paisa,reason,status,created_at").in("status",["requested","approved","processing"]).order("created_at",{ascending:true}).limit(100),
          supabase.from("payouts").select("id,seller_id,amount_paisa,method,destination_masked,status,requested_at").in("status",["requested","under_review","approved","processing"]).order("requested_at",{ascending:true}).limit(100)
        ]);
        if (alive) {
          if (paymentsResult.error || refundsResult.error || payoutsResult.error) setAdminQueuesNotice("Some finance queues could not be loaded. Check role permissions and database migrations.");
          setAdminPayments((paymentsResult.data ?? []).map(({evidence_uri,...payment})=>({...payment,evidence_submitted:Boolean(evidence_uri)})) as typeof adminPayments);
          setAdminRefunds((refundsResult.data ?? []) as typeof adminRefunds);
          setAdminPayouts((payoutsResult.data ?? []) as typeof adminPayouts);
        }
      }
      if (loadedRoles.some((role) => ["super_admin","finance_admin","support_admin"].includes(role))) {
        const {data: queue,error:queueError}=await supabase.from("orders")
          .select("id,order_number,feature_key,status,total_paisa,currency,created_at")
          .order("created_at",{ascending:false}).limit(100);
        if(alive){
          if(queueError) setAdminQueuesNotice("Order queue could not be loaded for this role.");
          else setAdminOrders((queue ?? []) as typeof adminOrders);
        }
      }
      if (loadedRoles.some((role) => ["super_admin","content_admin","finance_admin"].includes(role))) {
        const {data: campaigns,error:campaignError}=await supabase.rpc("admin_list_paid_campaigns",{p_review_status:"pending",p_limit:100});
        if(alive){
          if(campaignError) setPaidCampaignNotice("Paid campaign review queue unavailable. Apply migration 0019 and check permissions.");
          else setPaidCampaignQueue((campaigns??[]) as typeof paidCampaignQueue);
        }
      }
      if (loadedRoles.some((role) => ["super_admin","content_admin","seller_admin"].includes(role))) {
        const {data: moderation,error:moderationError}=await supabase.from("digital_products")
          .select("id,status,created_at,title,price_paisa,seller_id").eq("status","pending_review").order("created_at",{ascending:true}).limit(100);
        if(alive){
          if(moderationError) setAdminModerationNotice("Moderation queue could not be loaded.");
          else setAdminModerationRows((moderation ?? []) as typeof adminModerationRows);
        }
        const {data: affiliateQueue,error: affiliateQueueError}=await supabase.rpc("admin_list_affiliate_programs",{
          p_status:"pending_review",p_limit:100,p_offset:0
        });
        if(alive){
          if(affiliateQueueError) setAffiliateProgramNotice("Affiliate program review queue unavailable. Apply migration 0018 and check permissions.");
          else setAffiliateProgramQueue((affiliateQueue ?? []) as typeof affiliateProgramQueue);
        }
      }
      if (loadedRoles.some((role) => ["super_admin","finance_admin","content_admin","seller_admin","support_admin","analyst"].includes(role))) {
        const { data: audit, error: auditError } = await supabase.from("audit_logs")
          .select("id,action,entity_type,entity_id,created_at")
          .order("created_at",{ascending:false}).limit(25);
        if (alive) {
          if (auditError) setAuditLogsNotice("Audit history is unavailable for this account.");
          else setRecentAuditLogs((audit ?? []) as typeof recentAuditLogs);
        }
      }
      if(loadedRoles.includes("seller")){
        const {data:ownedProducts,error:ownedProductsError}=await supabase.from("digital_products")
          .select("id,title,price_paisa,status,created_at").eq("seller_id",session.user.id)
          .order("created_at",{ascending:false}).limit(100);
        if(alive){
          if(!ownedProductsError) setSellerDigitalProducts((ownedProducts??[]) as typeof sellerDigitalProducts);
        }
      }
      const { data: sellerApplication } = await supabase.from("seller_profiles")
        .select("business_name,verification_status").eq("user_id",session.user.id).maybeSingle();
      if (alive && sellerApplication) {
        setSellerBusinessName(sellerApplication.business_name ?? "");
        setSellerApplicationStatus(sellerApplication.verification_status ?? null);
      } else if (alive) {
        setSellerApplicationStatus(null);
      }
      setLoading(false);
    };
    void load();
    const { data: listener } = supabase.auth.onAuthStateChange((event) => {
      if (event === "PASSWORD_RECOVERY") setAuthMode("update");
      void load();
    });
    return () => { alive = false; listener.subscription.unsubscribe(); };
  }, []);

  const submitAuth = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!supabase || authBusy) return;
    setAuthBusy(true);
    setAuthNotice("");
    try {
      if (authMode === "signup") {
        const { error } = await supabase.auth.signUp({
          email: authEmail.trim(),
          password: authPassword,
          options: { data: { display_name: displayName.trim() } }
        });
        if (error) throw error;
        setAuthNotice("Account request received. Check your email if confirmation is enabled.");
      } else if (authMode === "forgot") {
        const { error } = await supabase.auth.resetPasswordForEmail(authEmail.trim(), {
          redirectTo: window.location.origin
        });
        if (error) throw error;
        setAuthNotice("If the address is registered, a password recovery email has been requested.");
      } else if (authMode === "update") {
        const { error } = await supabase.auth.updateUser({ password: authPassword });
        if (error) throw error;
        setAuthNotice("Password updated. You can continue using your account.");
        setAuthMode("login");
        setAuthPassword("");
      } else {
        const { error } = await supabase.auth.signInWithPassword({
          email: authEmail.trim(), password: authPassword
        });
        if (error) throw error;
        setAuthNotice("Signed in successfully.");
      }
    } catch (error) {
      setAuthNotice(error instanceof Error ? error.message : "Authentication request failed.");
    } finally {
      setAuthBusy(false);
    }
  };

  const downloadDigitalDelivery = async (deliveryId:string) => {
    if(!supabase || digitalDownloadBusy) return;
    setDigitalDownloadBusy(deliveryId);setDigitalDownloadNotice("");
    try{
      const {data,error}=await supabase.functions.invoke("digital-product-download",{body:{delivery_id:deliveryId}});
      if(error) throw error;
      if(typeof data?.signed_url!=="string" || !data.signed_url.startsWith("https://")) throw new Error("Invalid signed download response");
      const link=document.createElement("a");link.href=data.signed_url;link.target="_blank";link.rel="noopener noreferrer";
      document.body.appendChild(link);link.click();link.remove();
      setDigitalDeliveries(current=>current.map(item=>item.id===deliveryId?{...item,download_count:item.download_count+1}:item));
      setDigitalDownloadNotice("A short-lived secure download link was created.");
    }catch{
      setDigitalDownloadNotice("Download was denied or unavailable. Check the order, expiry and remaining download limit.");
    }finally{setDigitalDownloadBusy(null);}
  };

  const loadAdminUsers = async (offset = 0, search = adminUserSearch) => {
    if (!supabase || adminUsersBusy) return;
    setAdminUsersBusy(true);
    setAdminUsersNotice("");
    try {
      const { data, error } = await supabase.rpc("admin_list_users", {
        p_search: search.trim() || null, p_limit: 50, p_offset: offset
      });
      if (error) throw error;
      setAdminUsers((data ?? []) as typeof adminUsers);
      setAdminUserOffset(offset);
    } catch {
      setAdminUsersNotice("Could not load users. Please retry.");
    } finally {
      setAdminUsersBusy(false);
    }
  };

  const changeUserRole = async (userId: string, grant: boolean) => {
    if (!supabase || !roles.includes("super_admin")) return;
    setAdminUsersBusy(true);
    setAdminUsersNotice("");
    try {
      const { error } = await supabase.rpc("admin_set_user_role", {
        p_user_id: userId, p_role: roleChoice, p_grant: grant
      });
      if (error) throw error;
      const { data: refreshed, error: refreshError } = await supabase.rpc("admin_list_users", {
        p_search: adminUserSearch.trim() || null, p_limit: 50, p_offset: adminUserOffset
      });
      if (refreshError) throw refreshError;
      setAdminUsers((refreshed ?? []) as typeof adminUsers);
      setAdminUsersNotice(grant ? "Role granted and audit logged." : "Role revoked and audit logged.");
    } catch {
      setAdminUsersNotice("Role change was rejected. Check permissions and try again.");
    } finally {
      setAdminUsersBusy(false);
    }
  };

  const loadModerationQueue = async (table=adminModerationTable) => {
    if(!supabase) return;
    const allowed=["digital_products","service_listings","classified_listings","physical_products","courses","business_directory_entries","job_posts","events","print_products"];
    if(!allowed.includes(table)){setAdminModerationNotice("Unsupported listing type.");return;}
    const query=table==="digital_products"
      ?supabase.from(table).select("id,status,created_at,title,price_paisa,seller_id")
      :supabase.from(table).select("id,status,created_at");
    const {data,error}=await query.eq("status","pending_review").order("created_at",{ascending:true}).limit(100);
    if(error){setAdminModerationNotice("Moderation queue unavailable for this listing type.");return;}
    setAdminModerationRows((data ?? []) as typeof adminModerationRows);
    setAdminModerationNotice("");
  };

  const moderateListing = async (listingId:string,decision:"published"|"rejected"|"suspended") => {
    if(!supabase || adminDecisionBusy) return;
    if(adminDecisionReason.trim().length<5){setAdminModerationNotice("মডারেশনের কারণ কমপক্ষে ৫ অক্ষরের হতে হবে।");return;}
    setAdminDecisionBusy(listingId);setAdminModerationNotice("");
    try{
      const {error}=await supabase.rpc("admin_moderate_listing",{p_table:adminModerationTable,p_listing_id:listingId,p_decision:decision,p_reason:adminDecisionReason.trim()});
      if(error) throw error;
      await loadModerationQueue();
      setAdminDecisionReason("");setAdminModerationNotice("Listing moderation decision saved and audit logged.");
    }catch{setAdminModerationNotice("Moderation was rejected. Check listing status, supported decision and permissions.");}
    finally{setAdminDecisionBusy(null);}
  };

  const reviewAffiliateProgram = async (programId:string,decision:"approved"|"rejected"|"paused") => {
    if(!supabase || adminDecisionBusy) return;
    if(adminDecisionReason.trim().length<5){setAffiliateProgramNotice("Review reason must be at least 5 characters.");return;}
    setAdminDecisionBusy(programId);setAffiliateProgramNotice("");
    try{
      const {error}=await supabase.rpc("admin_review_affiliate_program",{
        p_program_id:programId,p_decision:decision,p_reason:adminDecisionReason.trim()
      });
      if(error) throw error;
      const {data,error:queueError}=await supabase.rpc("admin_list_affiliate_programs",{
        p_status:"pending_review",p_limit:100,p_offset:0
      });
      if(queueError) throw queueError;
      setAffiliateProgramQueue((data ?? []) as typeof affiliateProgramQueue);
      setAdminDecisionReason("");
      setAffiliateProgramNotice("Affiliate program decision saved and audit logged.");
    }catch{setAffiliateProgramNotice("Affiliate program review was rejected. Check its current state and your permissions.");}
    finally{setAdminDecisionBusy(null);}
  };

  const createCampaignCheckout = async () => {
    if(!supabase||campaignBusy) return;
    const title=campaignTitle.trim(), amount=Math.round(Number(campaignAmount)*100);
    if(title.length<4||!Number.isSafeInteger(amount)||amount<=0){setCampaignNotice("Enter a campaign title and a valid amount greater than ৳0.");return;}
    if(campaignType==="advertising"&&(!campaignAdvertiser.trim()||!campaignPlacement.trim())){setCampaignNotice("Enter advertiser name and ad placement.");return;}
    setCampaignBusy(true);setCampaignNotice("");
    try{
      const {data:{user},error:userError}=await supabase.auth.getUser();
      if(userError||!user) throw new Error("Sign in required.");
      let campaignId:string;
      if(campaignType==="advertising"){
        const {data,error}=await supabase.from("ad_campaigns").insert({
          owner_id:user.id,title,advertiser_name:campaignAdvertiser.trim(),placement:campaignPlacement.trim(),budget_paisa:amount
        }).select("id").single();
        if(error||!data) throw error??new Error("Campaign creation failed.");
        campaignId=data.id;
      }else{
        const {data,error}=await supabase.from("sponsored_campaigns").insert({
          sponsor_id:user.id,title,content:{description:campaignPlacement.trim()},price_paisa:amount
        }).select("id").single();
        if(error||!data) throw error??new Error("Sponsored promotion creation failed.");
        campaignId=data.id;
      }
      const {data:checkout,error:checkoutError}=await supabase.rpc("request_campaign_checkout",{
        p_campaign_type:campaignType,p_campaign_id:campaignId,
        p_idempotency_key:"campaign-"+campaignId+"-"+Date.now().toString(36)
      });
      if(checkoutError||!checkout) throw checkoutError??new Error("Campaign checkout failed.");
      const result=checkout as {payment_id:string;amount_paisa:number};
      setCampaignPayment({campaign_type:campaignType,campaign_id:campaignId,payment_id:result.payment_id,amount_paisa:result.amount_paisa});
      setCampaignNotice("Campaign saved. Send Money করে Transaction ID জমা দিন; Finance Admin টাকা পাওয়ার বিষয়টি যাচাই না করা পর্যন্ত campaign চালু হবে না।");
    }catch(error){setCampaignNotice(error instanceof Error?error.message:"Campaign checkout could not be created.");}
    finally{setCampaignBusy(false);}
  };
  const submitCampaignEvidence = async () => {
    if(!supabase||!campaignPayment||campaignBusy) return;
    if(campaignProviderReference.trim().length<4||campaignProviderReference.trim().length>200){
      setCampaignNotice("সঠিক Transaction ID দিন।");return;
    }
    setCampaignBusy(true);setCampaignNotice("");
    try{
      const {error}=await supabase.rpc("submit_campaign_manual_payment",{
        p_payment_id:campaignPayment.payment_id,
        p_payment_method:campaignPaymentMethod,
        p_transaction_id:campaignProviderReference.trim()
      });
      if(error) throw error;
      setCampaignNotice("Transaction ID জমা হয়েছে। Finance Admin টাকা পাওয়ার বিষয়টি যাচাই করে অনুমোদন দেবেন; যাচাইয়ের আগে ক্যাম্পেইন চালু হবে না।");
      setCampaignPayment(null);setCampaignProviderReference("");setCampaignPaymentMethod("bkash");
      setCampaignTitle("");setCampaignAdvertiser("");setCampaignPlacement("");setCampaignAmount("");
    }catch(error){setCampaignNotice(error instanceof Error?error.message:"পেমেন্ট তথ্য জমা হয়নি।");}
    finally{setCampaignBusy(false);}
  };

  const reviewPaidCampaign = async (campaign:typeof paidCampaignQueue[number],decision:"approved"|"rejected"|"paused") => {
    if(!supabase||adminDecisionBusy) return;
    if(adminDecisionReason.trim().length<5){setPaidCampaignNotice("Review reason must be at least 5 characters.");return;}
    setAdminDecisionBusy(campaign.campaign_id);setPaidCampaignNotice("");
    try{
      const {error}=await supabase.rpc("admin_review_paid_campaign",{
        p_campaign_type:campaign.campaign_type,p_campaign_id:campaign.campaign_id,
        p_decision:decision,p_reason:adminDecisionReason.trim()
      });
      if(error) throw error;
      const {data,error:queueError}=await supabase.rpc("admin_list_paid_campaigns",{p_review_status:"pending",p_limit:100});
      if(queueError) throw queueError;
      setPaidCampaignQueue((data??[]) as typeof paidCampaignQueue);
      setAdminDecisionReason("");
      setPaidCampaignNotice("Campaign decision saved. Activation still requires approved payment.");
    }catch{setPaidCampaignNotice("Campaign review was rejected. Check payment, campaign state and permissions.");}
    finally{setAdminDecisionBusy(null);}
  };

  const refreshAdminQueues = async () => {
    if (!supabase) return;
    const [paymentsResult,refundsResult,payoutsResult,ordersResult] = await Promise.all([
      supabase.from("payments").select("id,order_id,provider,provider_reference,amount_paisa,status,evidence_uri,created_at").eq("status","submitted").order("created_at",{ascending:true}).limit(100),
      supabase.from("refunds").select("id,payment_id,amount_paisa,reason,status,created_at").in("status",["requested","approved","processing"]).order("created_at",{ascending:true}).limit(100),
      supabase.from("payouts").select("id,seller_id,amount_paisa,method,destination_masked,status,requested_at").in("status",["requested","under_review","approved","processing"]).order("requested_at",{ascending:true}).limit(100),
      supabase.from("orders").select("id,order_number,feature_key,status,total_paisa,currency,created_at").order("created_at",{ascending:false}).limit(100)
    ]);
    if(paymentsResult.error||refundsResult.error||payoutsResult.error||ordersResult.error) throw new Error("One or more admin queues could not be refreshed.");
    setAdminPayments((paymentsResult.data ?? []).map(({evidence_uri,...payment})=>({...payment,evidence_submitted:Boolean(evidence_uri)})) as typeof adminPayments);
    setAdminRefunds((refundsResult.data ?? []) as typeof adminRefunds);
    setAdminPayouts((payoutsResult.data ?? []) as typeof adminPayouts);
    setAdminOrders((ordersResult.data ?? []) as typeof adminOrders);
    const {data:summary,error:summaryError}=await supabase.rpc("admin_finance_reconciliation");
    if(summaryError) throw summaryError;
    setFinanceSummary(summary as typeof financeSummary);
  };

  const completeAdminRefund = async (refundId:string) => {
    if(!supabase || adminDecisionBusy) return;
    if(adminDecisionReason.trim().length<5 || adminRefundProviderReference.trim().length<4 || !/^https:\/\//i.test(adminRefundProof.trim())){
      setAdminQueuesNotice("Refund completion requires a reason, provider reference and HTTPS proof URL.");return;
    }
    setAdminDecisionBusy(refundId);setAdminQueuesNotice("");
    try{
      const {error}=await supabase.rpc("admin_complete_refund",{
        p_refund_id:refundId,p_provider_reference:adminRefundProviderReference.trim(),
        p_proof_uri:adminRefundProof.trim(),p_reason:adminDecisionReason.trim()
      });
      if(error) throw error;
      await refreshAdminQueues();
      setAdminDecisionReason("");setAdminRefundProviderReference("");setAdminRefundProof("");
      setAdminQueuesNotice("Provider-confirmed refund completion recorded and reconciliation refreshed.");
    }catch{setAdminQueuesNotice("Refund completion was rejected. Verify provider confirmation, refund state and permissions.");}
    finally{setAdminDecisionBusy(null);}
  };

  const reviewAdminFinanceItem = async (kind:"payment"|"refund"|"payout",id:string,decision:"approved"|"rejected"|"paid") => {
    if(!supabase || adminDecisionBusy) return;
    if(adminDecisionReason.trim().length<5){setAdminQueuesNotice("প্রতিটি সিদ্ধান্তের জন্য কমপক্ষে ৫ অক্ষরের কারণ লিখুন।");return;}
    if(kind==="payment" && decision==="approved" && !adminPaymentReceiptVerified){setAdminQueuesNotice("Approve করার আগে Send Money-এর টাকা ও Transaction ID নিজের bKash/Rocket/Nagad অ্যাপে যাচাই করে নিশ্চিত করুন।");return;}
    if(kind==="payout" && decision==="paid" && !/^https:\/\//i.test(adminPayoutProof.trim())){setAdminQueuesNotice("পেমেন্টের প্রমাণের HTTPS URL দিন; যাচাই ছাড়া Paid করা যাবে না।");return;}
    setAdminDecisionBusy(id);setAdminQueuesNotice("");
    try{
      const rpc=kind==="payment"?"admin_review_payment":kind==="refund"?"admin_review_refund":"admin_review_payout";
      const args=kind==="payment"?{p_payment_id:id,p_decision:decision,p_reason:adminDecisionReason.trim()}
        :kind==="refund"?{p_refund_id:id,p_decision:decision,p_reason:adminDecisionReason.trim()}
        :{p_payout_id:id,p_decision:decision,p_reason:adminDecisionReason.trim(),p_proof_uri:decision==="paid"?adminPayoutProof.trim():null};
      const {error}=await supabase.rpc(rpc,args);
      if(error) throw error;
      await refreshAdminQueues();
      setAdminQueuesNotice("সিদ্ধান্ত সংরক্ষিত হয়েছে এবং হিসাব পুনরায় লোড হয়েছে।");
      setAdminDecisionReason(""); if(kind==="payment" && decision==="approved") setAdminPaymentReceiptVerified(false); if(decision==="paid") setAdminPayoutProof("");
    }catch{setAdminQueuesNotice("সিদ্ধান্ত সম্পন্ন হয়নি। অনুমতি, বর্তমান অবস্থা ও Database Migration যাচাই করুন।");}
    finally{setAdminDecisionBusy(null);}
  };

  const submitServiceForReview = async (listingId: string) => {
    if (!supabase || serviceBusy) return;
    setServiceBusy(true); setServiceNotice("");
    try {
      const { data: { user } } = await supabase.auth.getUser();
      if (!user) throw new Error("Sign in required.");
      const { data: submitted, error } = await supabase.from("service_listings").update({status:"pending_review"})
        .eq("id",listingId).eq("seller_id",user.id).eq("status","draft").select("id").maybeSingle();
      if (error || !submitted) throw error ?? new Error("Listing is no longer a draft.");
      const { data, error: listError } = await supabase.from("service_listings")
        .select("id,title,price_paisa,status,created_at").eq("seller_id",user.id)
        .order("created_at",{ascending:false}).limit(50);
      if (listError) throw listError;
      setServiceListings((data ?? []) as typeof serviceListings);
      setServiceNotice("Listing submitted for administrator moderation.");
    } catch {
      setServiceNotice("Could not submit this listing. Verify seller approval and listing status.");
    } finally { setServiceBusy(false); }
  };

  const createServiceListing = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!supabase || serviceBusy || !roles.includes("seller")) return;
    const taka = Number(servicePrice);
    if (!Number.isFinite(taka) || taka < 0 || taka > 1000000000) {
      setServiceNotice("Enter a valid price in BDT."); return;
    }
    setServiceBusy(true); setServiceNotice("");
    try {
      const { data: { user } } = await supabase.auth.getUser();
      if (!user) throw new Error("Sign in required.");
      const { error } = await supabase.from("service_listings").insert({
        seller_id:user.id, title:serviceTitle.trim(), description:serviceDescription.trim(),
        price_paisa:Math.round(taka*100), delivery_days:Number(serviceDeliveryDays), status:"draft"
      });
      if (error) throw error;
      const { data, error: listError } = await supabase.from("service_listings")
        .select("id,title,price_paisa,status,created_at").eq("seller_id",user.id)
        .order("created_at",{ascending:false}).limit(50);
      if (listError) throw listError;
      setServiceListings((data ?? []) as typeof serviceListings);
      setServiceTitle(""); setServiceDescription(""); setServicePrice(""); setServiceDeliveryDays("3");
      setServiceNotice("Service listing saved as draft. Submit for moderation after reviewing the details.");
    } catch (error) {
      setServiceNotice(error instanceof Error && error.message.includes("row-level security")
        ? "Only approved sellers can create or edit listings."
        : "Could not save this listing. Check the fields and your seller verification status.");
    } finally { setServiceBusy(false); }
  };

  const createDigitalProduct = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!supabase || digitalProductBusy || !roles.includes("seller")) return;
    const taka=Number(digitalProductPrice);
    if (!Number.isFinite(taka) || taka < 0 || taka > 1000000000) { setDigitalProductNotice("Enter a valid price in BDT."); return; }
    if (!digitalProductFile) { setDigitalProductNotice("Choose the digital product file first."); return; }
    if (digitalProductFile.size <= 0 || digitalProductFile.size > 100*1024*1024) { setDigitalProductNotice("File must be between 1 byte and 100 MB."); return; }
    setDigitalProductBusy(true);setDigitalProductNotice("");
    let uploadedPath:string|null=null;
    try {
      const {data:{user}}=await supabase.auth.getUser();
      if(!user) throw new Error("Sign in required.");
      const safeName=digitalProductFile.name.replace(/[^a-zA-Z0-9._-]/g,"_").slice(-120) || "digital-file";
      uploadedPath=user.id+"/"+crypto.randomUUID()+"-"+safeName;
      const {error:uploadError}=await supabase.storage.from("digital-deliveries").upload(uploadedPath,digitalProductFile,{upsert:false,contentType:digitalProductFile.type || "application/octet-stream"});
      if(uploadError) throw uploadError;
      const {data:createdProduct,error:insertError}=await supabase.from("digital_products").insert({
        seller_id:user.id,title:digitalProductTitle.trim(),description:digitalProductDescription.trim() || null,
        price_paisa:Math.round(taka*100),file_object_path:uploadedPath,version:1,status:"draft"
      }).select("id").single();
      if(insertError) throw insertError;
      setDigitalProductDraftId(createdProduct.id);
      setSellerDigitalProducts(current=>[{id:createdProduct.id,title:digitalProductTitle.trim(),price_paisa:Math.round(taka*100),status:"draft",created_at:new Date().toISOString()},...current]);
      setDigitalProductTitle("");setDigitalProductDescription("");setDigitalProductPrice("");setDigitalProductFile(null);
      const fileInput=document.getElementById("digital-product-file") as HTMLInputElement|null;
      if(fileInput) fileInput.value="";
      setDigitalProductNotice("Digital product and private file saved as a draft. Administrator moderation is required before publication.");
    } catch(error) {
      if(uploadedPath) await supabase.storage.from("digital-deliveries").remove([uploadedPath]);
      setDigitalProductNotice(error instanceof Error && /row.level security|permission|not allowed/i.test(error.message)
        ? "Upload denied. Confirm your seller account is approved."
        : "Could not save the digital product. Check the file, seller approval and connection.");
    } finally { setDigitalProductBusy(false); }
  };

  const submitDigitalProductForReview = async (draftId:string) => {
    if(!supabase || digitalProductBusy) return;
    setDigitalProductBusy(true);setDigitalProductNotice("");
    try{
      const {data:{user}}=await supabase.auth.getUser();
      if(!user) throw new Error("Sign in required.");
      const {data:updated,error}=await supabase.from("digital_products").update({status:"pending_review"})
        .eq("id",draftId).eq("seller_id",user.id).eq("status","draft")
        .select("id,status").maybeSingle();
      if(error) throw error;
      if(!updated) throw new Error("Draft not editable");
      setSellerDigitalProducts(current=>current.map(item=>item.id===draftId?{...item,status:"pending_review"}:item));
      if(digitalProductDraftId===draftId) setDigitalProductDraftId(null);
      setDigitalProductNotice("Product submitted for administrator review.");
    }catch{
      setDigitalProductNotice("Could not submit this draft. Confirm seller approval and that the draft is still editable.");
    }finally{setDigitalProductBusy(false);}
  };

  const deliverDigitalProductOrder = async (orderId:string,productId:string) => {
    if(!supabase || sellerDeliveryBusy) return;
    setSellerDeliveryBusy(orderId);setOrdersNotice("");
    try{
      const {data:{user}}=await supabase.auth.getUser();
      if(!user) throw new Error("Sign in required.");
      const {data:product,error:productError}=await supabase.from("digital_products")
        .select("file_object_path").eq("id",productId).eq("seller_id",user.id).single();
      if(productError || !product?.file_object_path) throw new Error("Product file unavailable.");
      const {error}=await supabase.rpc("seller_deliver_digital_product",{
        p_order_id:orderId,p_product_id:productId,p_storage_object_path:product.file_object_path,
        p_idempotency_key:crypto.randomUUID()
      });
      if(error) throw error;
      setSellerOrders(current=>current.map(order=>order.id===orderId?{...order,status:"fulfilled"}:order));
      setOrdersNotice("Digital product delivered securely. The customer can now use Secure download.");
    }catch{
      setOrdersNotice("Delivery failed. Confirm the order is paid, the product is still published, and its purchased version matches.");
    }finally{setSellerDeliveryBusy(null);}
  };

  const createDigitalProductOrder = async (productId:string) => {
    if(!supabase || digitalCheckoutBusy) return;
    setDigitalCheckoutBusy(productId);setDigitalCheckoutNotice("");setDigitalPayment(null);
    try{
      const {data:{user}}=await supabase.auth.getUser();
      if(!user) throw new Error("Sign in required.");
      const {data:orderId,error}=await supabase.rpc("create_digital_product_order",{
        p_product_id:productId,p_checkout_key:crypto.randomUUID()
      });
      if(error) throw error;
      const {data:order,error:orderReadError}=await supabase.from("orders")
        .select("id,order_number,feature_key,status,total_paisa,currency,created_at")
        .eq("id",orderId).maybeSingle();
      if(orderReadError || !order) throw new Error("Order created but could not be read back.");
      const {data:payment,error:paymentError}=await supabase.from("payments")
        .select("id,amount_paisa,status").eq("order_id",orderId).eq("status","pending").maybeSingle();
      if(paymentError || !payment) throw new Error("Order exists, but its pending payment could not be loaded.");
      setCustomerOrders(current=>[order as typeof customerOrders[number],...current.filter(item=>item.id!==order.id)]);
      setDigitalPayment({order_id:orderId,payment_id:payment.id,amount_paisa:payment.amount_paisa});
      setDigitalCheckoutNotice("Order created. Send Money and submit the Transaction ID below; Finance Admin must verify receipt before the order is paid.");
    }catch(error){
      setDigitalCheckoutNotice(error instanceof Error && /not enabled/i.test(error.message)
        ?"Digital Products Marketplace is currently disabled by Admin."
        :"Could not create the order. Confirm the product is published and checkout is enabled.");
    }finally{setDigitalCheckoutBusy(null);}
  };

  const submitDigitalPayment = async () => {
    if(!supabase||!digitalPayment||digitalPaymentBusy) return;
    if(digitalTransactionId.trim().length<4||digitalTransactionId.trim().length>200){
      setDigitalCheckoutNotice("সঠিক Transaction ID দিন।");return;
    }
    setDigitalPaymentBusy(true);setDigitalCheckoutNotice("");
    try{
      const {error}=await supabase.rpc("submit_campaign_manual_payment",{
        p_payment_id:digitalPayment.payment_id,
        p_payment_method:digitalPaymentMethod,
        p_transaction_id:digitalTransactionId.trim()
      });
      if(error) throw error;
      setDigitalPayment(null);setDigitalTransactionId("");setDigitalPaymentMethod("bkash");
      setDigitalCheckoutNotice("Transaction ID জমা হয়েছে। Finance Admin টাকা পাওয়ার বিষয়টি যাচাই করে অর্ডার Paid করবেন।");
    }catch(error){setDigitalCheckoutNotice(error instanceof Error?error.message:"পেমেন্ট তথ্য জমা হয়নি।");}
    finally{setDigitalPaymentBusy(false);}
  };

  const saveProfile = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!supabase || profileBusy) return;
    setProfileBusy(true);
    setProfileNotice("");
    try {
      const { data: { user } } = await supabase.auth.getUser();
      if (!user) throw new Error("Sign in required.");
      const { error } = await supabase.from("profiles").update({
        display_name: profileName.trim(), phone: profilePhone.trim() || null, updated_at: new Date().toISOString()
      }).eq("id", user.id);
      if (error) throw error;
      setProfileNotice("Profile updated successfully.");
    } catch {
      setProfileNotice("Profile update failed. Please check your details and retry.");
    } finally {
      setProfileBusy(false);
    }
  };

  const reviewSeller = async (sellerId: string, decision: "approved" | "rejected" | "suspended") => {
    if (!supabase || sellerQueueBusy) return;
    const reason = decision === "approved" ? "Seller application verified by administrator" : decision === "rejected" ? "Seller application did not meet verification requirements" : "Seller account suspended after administrator review";
    setSellerQueueBusy(sellerId);
    setSellerQueueNotice("");
    try {
      const { error } = await supabase.rpc("admin_review_seller", {
        p_seller_id: sellerId, p_decision: decision, p_reason: reason
      });
      if (error) throw error;
      setSellerQueue((items) => items.filter((item) => item.user_id !== sellerId));
      setSellerQueueNotice("Seller review saved and audit logged.");
    } catch (error) {
      setSellerQueueNotice(error instanceof Error ? error.message : "Seller review failed.");
    } finally {
      setSellerQueueBusy(null);
    }
  };

  const submitSellerApplication = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!supabase || sellerApplicationBusy) return;
    setSellerApplicationBusy(true);
    setSellerApplicationNotice("");
    try {
      const { data, error } = await supabase.rpc("submit_seller_application", {
        p_business_name: sellerBusinessName.trim()
      });
      if (error) throw error;
      setSellerApplicationStatus(String(data));
      setSellerApplicationNotice("Seller application submitted. Admin verification is required before seller tools are enabled.");
    } catch (error) {
      setSellerApplicationNotice(error instanceof Error ? error.message : "Could not submit seller application.");
    } finally {
      setSellerApplicationBusy(false);
    }
  };

  const signOut = async () => {
    if (!supabase) return;
    const { error } = await supabase.auth.signOut();
    setNotice(error ? "Could not sign out. Please try again." : "You have signed out.");
    if (!error) { setUserEmail(null); setRoles([]); setAuthPassword(""); setAuthMode("login"); }
  };

  const adminRoles: Role[] = ["super_admin","finance_admin","content_admin","seller_admin","support_admin","analyst"];
  const isAdmin = roles.some((r) => adminRoles.includes(r));
  const isSeller = roles.includes("seller");
  const canReviewSellers = roles.includes("super_admin") || roles.includes("seller_admin");
  const canManageUsers = roles.includes("super_admin") || roles.includes("support_admin") || roles.includes("seller_admin");
  const nav = isAdmin
    ? ["Overview","18 Income Features","Users & Sellers","Listings & Moderation","Orders & Payments","Commissions & Ledger","Refunds & Payouts","Reports","Audit & Security"]
    : isSeller
      ? ["Overview","My Listings","Orders","Digital Products","Advertising & Promotion","Courses & Events","Appointments","Earnings & Commissions","Payout Requests","Store Settings"]
      : ["Overview","Explore Marketplace","My Orders","Advertising & Promotion","Digital Products","Memberships","Tickets & Bookings","Support","Profile & Security"];

  return <div className="app-shell">
    <aside className="sidebar">
      <div className="brand"><span className="brand-mark">T</span><span>TakiyaHub<small>LEGAL INCOME PLATFORM</small></span></div>
      <div className="account">{userEmail ? <><small>Signed in as</small><strong>{userEmail}</strong><button className="signout-button" onClick={() => void signOut()}>Sign out</button></> : <><small>Workspace</small><strong>{supabase ? "Not signed in" : "Preview mode"}</strong></>}</div>
      <nav aria-label="Main navigation">{nav.map((item) => <button className={section === item ? "nav-item active" : "nav-item"} key={item} onClick={() => setSection(item)}>{item}</button>)}</nav>
      <div className="sidebar-foot">Secure workspace · Bangladesh</div>
    </aside>
    <main className="main">
      <header className="topbar"><div><span className="eyebrow">TAKIYAHUB WORKSPACE</span><h1>{section}</h1></div><span className="status">{loading ? "Connecting…" : userEmail ? "Account connected" : "Preview"}</span></header>
      {!supabase && <div className="notice">{notice} Add <code>VITE_SUPABASE_URL</code> and <code>VITE_SUPABASE_ANON_KEY</code> in the deployment environment. Never put a service-role key in frontend variables.</div>}
      {supabase && !userEmail && !loading && <section className="auth-panel">
        <span className="eyebrow">ACCOUNT ACCESS</span>
        <h2>{authMode === "signup" ? "Create your account" : authMode === "forgot" ? "Recover your password" : authMode === "update" ? "Set a new password" : "Sign in to TakiyaHub"}</h2>
        <p>Use your own account to open the customer, seller or administrator workspace.</p>
        <form className="auth-form" onSubmit={(event) => void submitAuth(event)}>
          {authMode === "signup" && <label>Display name<input value={displayName} onChange={(event) => setDisplayName(event.target.value)} maxLength={80} autoComplete="name" required /></label>}
          {authMode !== "update" && <label>Email address<input type="email" value={authEmail} onChange={(event) => setAuthEmail(event.target.value)} autoComplete="email" required /></label>}
          {authMode !== "forgot" && <label>{authMode === "update" ? "New password" : "Password"}<input type="password" value={authPassword} onChange={(event) => setAuthPassword(event.target.value)} minLength={8} autoComplete={authMode === "login" ? "current-password" : "new-password"} required /></label>}
          <button className="auth-submit" type="submit" disabled={authBusy}>{authBusy ? "Please wait…" : authMode === "signup" ? "Create account" : authMode === "forgot" ? "Send recovery email" : authMode === "update" ? "Update password" : "Sign in"}</button>
        </form>
        {authNotice && <div className="auth-message" role="status">{authNotice}</div>}
        <div className="auth-links">
          {authMode !== "login" && <button onClick={() => { setAuthMode("login"); setAuthNotice(""); }}>Back to sign in</button>}
          {authMode === "login" && <><button onClick={() => { setAuthMode("signup"); setAuthNotice(""); }}>Create account</button><button onClick={() => { setAuthMode("forgot"); setAuthNotice(""); }}>Forgot password?</button></>}
        </div>
      </section>}
      {userEmail && notice && <div className="notice">{notice}</div>}
      {userEmail && canManageUsers && section === "Users & Sellers" && <section className="panel admin-users-panel">
        <span className="eyebrow">ADMIN · USER MANAGEMENT</span>
        <h2>User directory</h2>
        <form className="admin-user-search" onSubmit={(event) => { event.preventDefault(); void loadAdminUsers(0,adminUserSearch); }}>
          <input aria-label="Search users" value={adminUserSearch} onChange={(event) => setAdminUserSearch(event.target.value)} placeholder="Search by display name or phone" />
          <button type="submit" disabled={adminUsersBusy}>{adminUsersBusy ? "Loading…" : "Search"}</button>
        </form>
        {adminUsersNotice && <div className="auth-message" role="status">{adminUsersNotice}</div>}
        {adminUsers.map((account) => <article className="admin-user-row" key={account.user_id}>
          <div className="admin-user-info"><strong>{account.display_name || "Unnamed user"}</strong><small>{account.phone || "No phone"} · Joined {new Date(account.created_at).toLocaleDateString()}</small><small>Roles: {account.roles.join(", ") || "none"} · Seller: {account.seller_status || "not applied"}</small><code>{account.user_id}</code></div>
          {roles.includes("super_admin") && <div className="admin-role-actions">
            <select aria-label="Role to change" value={roleChoice} onChange={(event) => setRoleChoice(event.target.value as Role)}>
              {(["customer","seller","support_admin","seller_admin","content_admin","finance_admin","analyst"] as Role[]).map((role) => <option key={role} value={role}>{role}</option>)}
            </select>
            <button disabled={adminUsersBusy || account.roles.includes(roleChoice)} onClick={() => void changeUserRole(account.user_id,true)}>Grant</button>
            <button disabled={adminUsersBusy || !account.roles.includes(roleChoice) || roleChoice === "super_admin"} onClick={() => void changeUserRole(account.user_id,false)}>Revoke</button>
          </div>}
        </article>)}
        <div className="admin-user-pagination">
          <button disabled={adminUsersBusy || adminUserOffset === 0} onClick={() => void loadAdminUsers(Math.max(0,adminUserOffset-50))}>Previous</button>
          <span>Showing {adminUsers.length} · Offset {adminUserOffset}</span>
          <button disabled={adminUsersBusy || adminUsers.length < 50} onClick={() => void loadAdminUsers(adminUserOffset+50)}>Next</button>
        </div>
      </section>}
      {userEmail && roles.includes("customer") && (section === "Digital Products" || section === "Explore Marketplace") && <section className="panel digital-marketplace-panel">
        <span className="eyebrow">CUSTOMER · DIGITAL PRODUCTS</span>
        <h2>Published digital products</h2>
        <p>Only administrator-approved products appear here. Orders are paid by manual Send Money review; files unlock only after Finance Admin confirms payment.</p>
        {digitalCheckoutNotice && <div className="auth-message" role="status">{digitalCheckoutNotice}</div>}
        {digitalCatalog.length===0?<p>No published digital products are currently available. The marketplace may be disabled or awaiting approved listings.</p>:digitalCatalog.map(product=><article className="seller-queue-item" key={product.id}>
          <div><strong>{product.title}</strong><small>{product.description || "Digital product"} · ৳{(product.price_paisa/100).toFixed(2)} · Version {product.version}</small></div>
          <button disabled={digitalCheckoutBusy!==null || digitalPayment!==null} onClick={()=>void createDigitalProductOrder(product.id)}>{digitalCheckoutBusy===product.id?"Creating order…":"Create order"}</button>
        </article>)}
        {digitalPayment && <div className="auth-message" role="group">
          <strong>Order payment: ৳{(digitalPayment.amount_paisa/100).toFixed(2)}</strong>
          <p>Send Money নম্বর: 01819971114</p>
          <p>bKash, Rocket অথবা Nagad থেকে Send Money করুন। টাকা পাঠানোর আগে নম্বর ও প্রাপকের নাম মিলিয়ে নিন।</p>
          <label>পেমেন্ট মাধ্যম<select value={digitalPaymentMethod} onChange={(event)=>setDigitalPaymentMethod(event.target.value as typeof digitalPaymentMethod)}>
            <option value="bkash">bKash</option><option value="rocket">Rocket</option><option value="nagad">Nagad</option>
          </select></label>
          <label>Transaction ID<input value={digitalTransactionId} onChange={(event)=>setDigitalTransactionId(event.target.value)} maxLength={200} placeholder="Send Money সম্পন্ন হলে Transaction ID দিন" /></label>
          <button disabled={digitalPaymentBusy} onClick={()=>void submitDigitalPayment()}>{digitalPaymentBusy?"জমা হচ্ছে…":"Transaction ID জমা দিন"}</button>
          <p>Admin টাকা পাওয়ার বিষয়টি যাচাই না করা পর্যন্ত অর্ডার Paid হবে না এবং ডাউনলোড চালু হবে না।</p>
        </div>}
      </section>}
      {userEmail && (roles.includes("customer") || isSeller) && <section className="panel orders-workspace-panel">
        <span className="eyebrow">ORDERS · PRIVATE WORKSPACE</span>
        <h2>{isSeller ? "Seller order management" : "My orders"}</h2>
        {ordersNotice && <div className="auth-message" role="status">{ordersNotice}</div>}
        {roles.includes("customer") && <><h3>Customer purchases ({customerOrders.length})</h3>
          {customerOrders.length === 0 ? <p>No customer orders yet.</p> : customerOrders.map((order) => <article className="seller-queue-item" key={order.id}>
            <div><strong>{order.order_number}</strong><small>{order.feature_key.replaceAll("_"," ")} · {new Date(order.created_at).toLocaleDateString()}</small></div>
            <div className="order-summary"><span>{order.status}</span><strong>৳{(order.total_paisa/100).toFixed(2)} {order.currency}</strong></div>
          </article>)}
          <h3>Secure digital downloads ({digitalDeliveries.length})</h3>
          {digitalDownloadNotice && <div className="auth-message" role="status">{digitalDownloadNotice}</div>}
          {digitalDeliveries.length===0?<p>No digital files are available for download yet.</p>:digitalDeliveries.map(item=><article className="seller-queue-item" key={item.id}>
            <div><strong>Order {item.order_id}</strong><small>{item.download_count} of {item.download_limit} downloads used · {item.expires_at?`Expires ${new Date(item.expires_at).toLocaleString()}`:"No expiry set"}</small></div>
            <button disabled={digitalDownloadBusy!==null || item.download_count>=item.download_limit || Boolean(item.expires_at && new Date(item.expires_at).getTime()<=Date.now())} onClick={()=>void downloadDigitalDelivery(item.id)}>{digitalDownloadBusy===item.id?"Preparing…":"Secure download"}</button>
          </article>)}</>}
        {isSeller && <><h3>Orders assigned to your seller account ({sellerOrders.length})</h3>
          {sellerOrders.length === 0 ? <p>No seller orders yet.</p> : sellerOrders.map((order) => {
            const productId=typeof order.metadata?.product_id==="string"?order.metadata.product_id:null;
            return <article className="seller-queue-item" key={order.id}>
              <div><strong>{order.order_number}</strong><small>{order.feature_key.replaceAll("_"," ")} · {new Date(order.created_at).toLocaleDateString()}</small></div>
              <div className="order-summary"><span>{order.status}</span><strong>৳{(order.total_paisa/100).toFixed(2)}</strong></div>
              {order.feature_key==="digital_products" && productId && ["paid","processing"].includes(order.status) && <button disabled={sellerDeliveryBusy!==null} onClick={()=>void deliverDigitalProductOrder(order.id,productId)}>{sellerDeliveryBusy===order.id?"Delivering…":"Deliver digital product"}</button>}
            </article>;
          })}
          {ordersNotice && <div className="auth-message" role="status">{ordersNotice}</div>}
          <h3>Commission & earnings statement</h3>
          {sellerStatementNotice && <div className="auth-message" role="status">{sellerStatementNotice}</div>}
          {sellerStatement?.totals && <div className="metric-grid">
            <article className="metric"><span>Pending commission</span><strong>৳{((sellerStatement.totals.pending_paisa??0)/100).toFixed(2)}</strong></article>
            <article className="metric"><span>Approved gross</span><strong>৳{((sellerStatement.totals.approved_gross_paisa??0)/100).toFixed(2)}</strong><small>Adjustments ৳{((sellerStatement.totals.approved_adjustments_paisa??0)/100).toFixed(2)}</small></article>
            <article className="metric"><span>Available for payout</span><strong>৳{((sellerStatement.totals.available_paisa??0)/100).toFixed(2)}</strong><small>After reserved and paid payouts</small></article>
            <article className="metric"><span>Paid out</span><strong>৳{((sellerStatement.totals.payout_paid_paisa??0)/100).toFixed(2)}</strong><small>Commission paid ৳{((sellerStatement.totals.paid_commission_paisa??0)/100).toFixed(2)}</small></article>
          </div>}
          {!sellerStatement?.items?.length ? <p>No commission entries yet. Earnings appear after an order payment is approved.</p> : sellerStatement.items.map(item=><article className="seller-queue-item" key={item.commission_id}>
            <div><strong>Order {item.order_id}</strong><small>{item.status} · {new Date(item.created_at).toLocaleDateString()} · Adjustment ৳{(item.adjustments_paisa/100).toFixed(2)}</small></div>
            <strong>৳{(item.net_paisa/100).toFixed(2)}</strong>
          </article>)} 
        </>}
      </section>}
      {userEmail && isSeller && <section className="panel seller-workspace-panel">
        <div className="seller-digital-upload">
          <span className="eyebrow">SELLER · DIGITAL PRODUCTS</span><h2>Upload a digital product</h2>
          <p>Files are private. New products remain drafts until administrator moderation. Maximum file size: 100 MB.</p>
          <form className="auth-form" onSubmit={(event)=>void createDigitalProduct(event)}>
            <label>Product title<input value={digitalProductTitle} onChange={(event)=>setDigitalProductTitle(event.target.value)} minLength={3} maxLength={180} required /></label>
            <label>Description (optional)<textarea value={digitalProductDescription} onChange={(event)=>setDigitalProductDescription(event.target.value)} maxLength={10000} rows={3} /></label>
            <label>Price (BDT)<input type="number" min="0" max="1000000000" step="0.01" value={digitalProductPrice} onChange={(event)=>setDigitalProductPrice(event.target.value)} required /></label>
            <label>Product file<input id="digital-product-file" type="file" onChange={(event)=>setDigitalProductFile(event.target.files?.[0]??null)} required /></label>
            <button className="auth-submit" type="submit" disabled={digitalProductBusy}>{digitalProductBusy?"Uploading securely…":"Upload and save as draft"}</button>
          </form>
          <h3>Your digital products ({sellerDigitalProducts.length})</h3>
          {sellerDigitalProducts.length===0?<p>No digital products uploaded yet.</p>:sellerDigitalProducts.map(item=><article className="seller-queue-item" key={item.id}>
            <div><strong>{item.title}</strong><small>৳{(item.price_paisa/100).toFixed(2)} · {item.status} · {new Date(item.created_at).toLocaleDateString()}</small></div>
            {item.status==="draft"&&<button type="button" disabled={digitalProductBusy} onClick={()=>void submitDigitalProductForReview(item.id)}>{digitalProductBusy?"Submitting…":"Submit for review"}</button>}
          </article>)}
          {digitalProductNotice && <div className="auth-message" role="status">{digitalProductNotice}</div>}
        </div>
        <span className="eyebrow">SELLER · LISTING WORKSPACE</span><h2>Create a service listing</h2>
        <p>New services start as drafts. Only approved seller accounts can write marketplace listings.</p>
        <form className="auth-form" onSubmit={(event) => void createServiceListing(event)}>
          <label>Service title<input value={serviceTitle} onChange={(event) => setServiceTitle(event.target.value)} minLength={3} maxLength={140} required /></label>
          <label>Description<textarea value={serviceDescription} onChange={(event) => setServiceDescription(event.target.value)} minLength={10} maxLength={5000} rows={4} required /></label>
          <label>Price (BDT)<input type="number" min="0" max="1000000000" step="0.01" value={servicePrice} onChange={(event) => setServicePrice(event.target.value)} required /></label>
          <label>Delivery time (days)<input type="number" min="0" max="365" value={serviceDeliveryDays} onChange={(event) => setServiceDeliveryDays(event.target.value)} required /></label>
          <button className="auth-submit" type="submit" disabled={serviceBusy}>{serviceBusy ? "Saving…" : "Save as draft"}</button>
        </form>
        {serviceNotice && <div className="auth-message" role="status">{serviceNotice}</div>}
        <h3>Your service listings ({serviceListings.length})</h3>
        {serviceListings.map((item) => <article className="seller-queue-item" key={item.id}>
          <div><strong>{item.title}</strong><small>৳{(item.price_paisa/100).toFixed(2)} · {item.status}</small></div>
          {item.status === "draft" && <button className="seller-submit-review" disabled={serviceBusy} onClick={() => void submitServiceForReview(item.id)}>Submit for review</button>}
        </article>)}
      </section>}
      {userEmail && <section className="panel seller-workspace-panel">
        <span className="eyebrow">AFFILIATE · REFERRAL EARNINGS</span>
        <h2>Affiliate commission statement</h2>
        {affiliateStatementNotice && <div className="auth-message" role="status">{affiliateStatementNotice}</div>}
        {affiliateStatement?.totals && <div className="metric-grid">
          <article className="metric"><span>Gross commission</span><strong>৳{((affiliateStatement.totals.approved_gross_paisa??0)/100).toFixed(2)}</strong></article>
          <article className="metric"><span>Refund adjustments</span><strong>৳{((affiliateStatement.totals.adjustments_paisa??0)/100).toFixed(2)}</strong></article>
          <article className="metric"><span>Net affiliate earnings</span><strong>৳{((affiliateStatement.totals.net_approved_paisa??0)/100).toFixed(2)}</strong></article>
          <article className="metric"><span>Reversed commission</span><strong>৳{((affiliateStatement.totals.reversed_gross_paisa??0)/100).toFixed(2)}</strong></article>
        </div>}
        {!affiliateStatement?.items?.length ? <p>No affiliate conversions yet. Eligible paid orders will appear here after referral attribution.</p> : affiliateStatement.items.map(item=><article className="seller-queue-item" key={item.commission_id}>
          <div><strong>Order {item.order_id}</strong><small>{item.status} · {new Date(item.created_at).toLocaleDateString()} · Refund adjustment ৳{(item.adjustments_paisa/100).toFixed(2)}</small></div>
          <strong>৳{(item.net_paisa/100).toFixed(2)}</strong>
        </article>)}
      </section>}
      {userEmail && !isAdmin && <section className="panel profile-panel">
        <span className="eyebrow">CUSTOMER · PROFILE & SECURITY</span><h2>My profile</h2>
        <form className="auth-form" onSubmit={(event) => void saveProfile(event)}>
          <label>Display name<input value={profileName} onChange={(event) => setProfileName(event.target.value)} maxLength={80} required /></label>
          <label>Phone number<input type="tel" value={profilePhone} onChange={(event) => setProfilePhone(event.target.value)} maxLength={30} /></label>
          <button className="auth-submit" type="submit" disabled={profileBusy}>{profileBusy ? "Saving…" : "Save profile"}</button>
        </form>
        {profileNotice && <div className="auth-message" role="status">{profileNotice}</div>}
      </section>}
      {userEmail && canReviewSellers && section === "Users & Sellers" && <section className="panel seller-queue-panel">
        <span className="eyebrow">ADMIN · SELLER VERIFICATION</span>
        <h2>Pending seller applications ({sellerQueue.length})</h2>
        {sellerQueueNotice && <div className="auth-message" role="status">{sellerQueueNotice}</div>}
        {sellerQueue.length === 0 ? <p>No pending seller applications are currently in the queue.</p> : sellerQueue.map((seller) => <article className="seller-queue-item" key={seller.user_id}>
          <div><strong>{seller.business_name}</strong><small>{seller.display_name || "No display name"} · {seller.phone || "No phone"}</small><small>{seller.verification_status} · {new Date(seller.submitted_at).toLocaleDateString()}</small></div>
          <div className="seller-queue-actions">
            <button disabled={sellerQueueBusy !== null} onClick={() => void reviewSeller(seller.user_id,"approved")}>Approve</button>
            <button disabled={sellerQueueBusy !== null} onClick={() => void reviewSeller(seller.user_id,"rejected")}>Reject</button>
          </div>
        </article>)}
      </section>}
      {userEmail && !isAdmin && <section className="panel seller-apply-panel">
        <span className="eyebrow">SELLER ONBOARDING</span>
        <h2>{sellerApplicationStatus ? "Your seller application" : "Start selling on TakiyaHub"}</h2>
        {sellerApplicationStatus ? <><p>Business: {sellerBusinessName || "Name not available"}</p><span className="tag">Status: {sellerApplicationStatus}</span></> : <form className="auth-form" onSubmit={(event) => void submitSellerApplication(event)}>
          <label>Business or shop name<input value={sellerBusinessName} onChange={(event) => setSellerBusinessName(event.target.value)} minLength={2} maxLength={120} required /></label>
          <button className="auth-submit" type="submit" disabled={sellerApplicationBusy}>{sellerApplicationBusy ? "Submitting…" : "Apply for seller verification"}</button>
        </form>}
        {sellerApplicationStatus === "rejected" && <button className="auth-submit seller-reapply" onClick={() => setSellerApplicationStatus(null)}>Update and reapply</button>}
        {sellerApplicationNotice && <div className="auth-message" role="status">{sellerApplicationNotice}</div>}
        <p>Seller features are enabled only after administrator approval. No payout or payment provider is activated here.</p>
      </section>}

      {userEmail && isAdmin && (section === "Commissions & Ledger" || section === "Reports") && <section className="panel admin-finance-panel">
        <span className="eyebrow">ADMIN · FINANCE RECONCILIATION</span>
        <h2>Financial control centre</h2>
        {financeSummaryNotice && <div className="auth-message" role="status">{financeSummaryNotice}</div>}
        {financeSummaryBusy && <p>Refreshing reconciliation…</p>}
        {financeSummary && <>
          <div className="metric-grid">
            <article className="metric"><span>Payment reviews</span><strong>{financeSummary.payments?.submitted_count ?? 0}</strong><small>Approved total ৳{((financeSummary.payments?.approved_total_paisa ?? 0)/100).toFixed(2)}</small></article>
            <article className="metric"><span>Open refunds</span><strong>{financeSummary.refunds?.open_count ?? 0}</strong><small>Completed ৳{((financeSummary.refunds?.completed_total_paisa ?? 0)/100).toFixed(2)}</small></article>
            <article className="metric"><span>Net approved commission</span><strong>৳{((financeSummary.commissions?.approved_net_paisa ?? 0)/100).toFixed(2)}</strong><small>Gross less adjustments</small></article>
            <article className="metric"><span>Open payouts</span><strong>{financeSummary.payouts?.open_count ?? 0}</strong><small>Paid ৳{((financeSummary.payouts?.paid_total_paisa ?? 0)/100).toFixed(2)}</small></article>
          </div>
          <div className="auth-message" role="status">Ledger exceptions: {financeSummary.unbalanced_journals ?? 0} unbalanced journals · Commission mismatches: {financeSummary.commission_mismatches ?? 0} · Pending commissions: {financeSummary.commissions?.pending_count ?? 0}</div>
          <h3>Advertising & sponsored revenue ledger</h3>
          {campaignReconciliationNotice && <div className="auth-message" role="status">{campaignReconciliationNotice}</div>}
          {campaignReconciliation && <div className="metric-grid">
            <article className="metric"><span>Advertising revenue</span><strong>৳{((campaignReconciliation.paid_advertising_paisa??0)/100).toFixed(2)}</strong></article>
            <article className="metric"><span>Sponsored revenue</span><strong>৳{((campaignReconciliation.paid_sponsored_paisa??0)/100).toFixed(2)}</strong></article>
            <article className="metric"><span>Paid campaign payments</span><strong>{campaignReconciliation.campaign_payment_count??0}</strong></article>
            <article className="metric"><span>Campaign journal entries</span><strong>{campaignReconciliation.posted_campaign_journals??0}</strong></article>
          </div>}
          {campaignReconciliation && <div className="auth-message" role="status">Missing campaign journals: {campaignReconciliation.missing_campaign_journals??0}</div>}
          <h3>Affiliate commission reconciliation</h3>
          {affiliateReconciliationNotice && <div className="auth-message" role="status">{affiliateReconciliationNotice}</div>}
          {affiliateReconciliation && <div className="metric-grid">
            <article className="metric"><span>Affiliate conversions</span><strong>{affiliateReconciliation.commission_count??0}</strong></article>
            <article className="metric"><span>Gross affiliate commission</span><strong>৳{((affiliateReconciliation.approved_gross_paisa??0)/100).toFixed(2)}</strong></article>
            <article className="metric"><span>Refund adjustments</span><strong>৳{((affiliateReconciliation.adjustments_paisa??0)/100).toFixed(2)}</strong></article>
            <article className="metric"><span>Net affiliate payable</span><strong>৳{((affiliateReconciliation.net_payable_paisa??0)/100).toFixed(2)}</strong></article>
          </div>}
          {affiliateReconciliation && <div className="auth-message" role="status">Unmatched attributed clicks: {affiliateReconciliation.unmatched_converted_clicks??0}</div>}
        </>}
      </section>}
      {userEmail && section === "Advertising & Promotion" && <section className="panel seller-workspace-panel">
        <span className="eyebrow">CAMPAIGN BILLING · MANUAL PAYMENT REVIEW</span>
        <h2>Create an advertising or sponsored campaign</h2>
        <p>Campaigns go live only after Finance verifies payment and an Admin approves the campaign. No payment gateway is automatically connected.</p>
        {campaignNotice && <div className="auth-message" role="status">{campaignNotice}</div>}
        {!campaignPayment ? <>
          <label>Campaign type<select value={campaignType} onChange={(event)=>setCampaignType(event.target.value as typeof campaignType)}>
            <option value="advertising">Advertising campaign</option><option value="sponsored_promotion">Sponsored promotion</option>
          </select></label>
          <label>Campaign title<input value={campaignTitle} onChange={(event)=>setCampaignTitle(event.target.value)} maxLength={160} placeholder="Campaign title" /></label>
          {campaignType==="advertising"&&<label>Advertiser name<input value={campaignAdvertiser} onChange={(event)=>setCampaignAdvertiser(event.target.value)} maxLength={120} placeholder="Business or advertiser" /></label>}
          <label>{campaignType==="advertising"?"Ad placement":"Promotion description"}<input value={campaignPlacement} onChange={(event)=>setCampaignPlacement(event.target.value)} maxLength={500} placeholder={campaignType==="advertising"?"Homepage banner, category placement…":"Describe the sponsored promotion"} /></label>
          <label>{campaignType==="advertising"?"Campaign budget (BDT)":"Promotion price (BDT)"}<input inputMode="decimal" value={campaignAmount} onChange={(event)=>setCampaignAmount(event.target.value)} placeholder="e.g. 1500" /></label>
          <button disabled={campaignBusy} onClick={()=>void createCampaignCheckout()}>{campaignBusy?"Creating…":"Create campaign & checkout"}</button>
        </>:<>
          <div className="metric"><span>Amount due for review</span><strong>৳{(campaignPayment.amount_paisa/100).toFixed(2)}</strong></div>
          <div className="auth-message" role="note">
            <strong>Send Money নম্বর: 01819971114</strong>
            <p>bKash, Rocket অথবা Nagad থেকে Send Money করে সঠিক পরিমাণ পাঠান। নিজের অ্যাপের Transaction ID ছাড়া অন্য কোনো তথ্য দেবেন না। টাকা পাঠানোর আগে নম্বর ও প্রাপকের নাম মিলিয়ে নিন।</p>
          </div>
          <label>পেমেন্ট মাধ্যম<select value={campaignPaymentMethod} onChange={(event)=>setCampaignPaymentMethod(event.target.value as typeof campaignPaymentMethod)}>
            <option value="bkash">bKash</option><option value="rocket">Rocket</option><option value="nagad">Nagad</option>
          </select></label>
          <label>Transaction ID<input value={campaignProviderReference} onChange={(event)=>setCampaignProviderReference(event.target.value)} maxLength={200} placeholder="Send Money সম্পন্ন হলে Transaction ID দিন" /></label>
          <button disabled={campaignBusy} onClick={()=>void submitCampaignEvidence()}>{campaignBusy?"জমা হচ্ছে…":"Transaction ID জমা দিন"}</button>
          <p className="muted">Admin টাকা পাওয়ার বিষয়টি যাচাই করবেন। Transaction ID জমা দিলেই পেমেন্ট সফল বা ক্যাম্পেইন চালু হবে না। প্রযোজ্য Send Money চার্জ থাকলে পাঠানোর আগে দেখে নিন।</p>
        </>}
      </section>}
      {userEmail && (roles.includes("super_admin") || roles.includes("content_admin") || roles.includes("finance_admin")) && section === "Listings & Moderation" && <section className="panel admin-moderation-panel">
        <span className="eyebrow">ADMIN · PAID CAMPAIGN REVIEW</span>
        <h2>Advertising & sponsored campaigns ({paidCampaignQueue.length})</h2>
        {paidCampaignNotice && <div className="auth-message" role="status">{paidCampaignNotice}</div>}
        <label>Decision reason<input value={adminDecisionReason} onChange={(event)=>setAdminDecisionReason(event.target.value)} minLength={5} maxLength={1000} placeholder="Explain campaign approval or rejection" /></label>
        {paidCampaignQueue.length===0?<p>No campaigns awaiting review.</p>:paidCampaignQueue.map(campaign=><article className="seller-queue-item" key={campaign.campaign_id}>
          <div><strong>{campaign.title}</strong><small>{campaign.campaign_type.replaceAll("_"," ")} · ৳{(campaign.amount_paisa/100).toFixed(2)} · Payment: {campaign.payment_status} · Review: {campaign.review_status}</small><small>{campaign.starts_at?new Date(campaign.starts_at).toLocaleString():"Start date not set"} – {campaign.ends_at?new Date(campaign.ends_at).toLocaleString():"No end date"}</small></div>
          <div className="seller-queue-actions">
            <button disabled={adminDecisionBusy!==null} onClick={()=>void reviewPaidCampaign(campaign,"approved")}>Approve</button>
            <button disabled={adminDecisionBusy!==null} onClick={()=>void reviewPaidCampaign(campaign,"rejected")}>Reject</button>
          </div>
        </article>)}
      </section>}
      {userEmail && (roles.includes("super_admin") || roles.includes("content_admin") || roles.includes("seller_admin")) && section === "Listings & Moderation" && <section className="panel admin-moderation-panel">
        <span className="eyebrow">ADMIN · AFFILIATE PROGRAM REVIEW</span>
        <h2>Affiliate program approvals ({affiliateProgramQueue.length})</h2>
        {affiliateProgramNotice && <div className="auth-message" role="status">{affiliateProgramNotice}</div>}
        <label>Decision reason<input value={adminDecisionReason} onChange={(event)=>setAdminDecisionReason(event.target.value)} minLength={5} maxLength={1000} placeholder="Explain the review decision" /></label>
        {affiliateProgramQueue.length===0?<p>No affiliate programs awaiting review.</p>:affiliateProgramQueue.map(program=><article className="seller-queue-item" key={program.id}>
          <div><strong>{program.program_name} · {program.merchant_name}</strong><small>{program.commission_bps/100}% commission · Owner {program.owner_id} · {new Date(program.created_at).toLocaleDateString()}</small><small><a href={program.destination_url} target="_blank" rel="noreferrer">Review destination</a></small></div>
          <div className="seller-queue-actions">
            <button disabled={adminDecisionBusy!==null} onClick={()=>void reviewAffiliateProgram(program.id,"approved")}>Approve</button>
            <button disabled={adminDecisionBusy!==null} onClick={()=>void reviewAffiliateProgram(program.id,"rejected")}>Reject</button>
          </div>
        </article>)}
      </section>}
      {userEmail && (roles.includes("super_admin") || roles.includes("content_admin") || roles.includes("seller_admin")) && section === "Listings & Moderation" && <section className="panel admin-moderation-panel">
        <span className="eyebrow">ADMIN · LISTING MODERATION</span><h2>Review pending listings</h2>
        <label>Listing category<select value={adminModerationTable} onChange={(event)=>{setAdminModerationTable(event.target.value);void loadModerationQueue(event.target.value);}}>
          {["digital_products","service_listings","classified_listings","physical_products","courses","business_directory_entries","job_posts","events","print_products"].map(table=><option key={table} value={table}>{table.replaceAll("_"," ")}</option>)}
        </select></label>
        {adminModerationNotice && <div className="auth-message" role="status">{adminModerationNotice}</div>}
        <p>Pending review: {adminModerationRows.length}</p>
        {adminModerationRows.length===0?<p>No pending listings in this category.</p>:adminModerationRows.map(item=><article className="seller-queue-item" key={item.id}>
          <div><strong>{item.title || item.id}</strong><small>{item.status} · {new Date(item.created_at).toLocaleString()}</small>{adminModerationTable==="digital_products"&&<small>Seller {item.seller_id} · Price ৳{((item.price_paisa??0)/100).toFixed(2)}</small>}</div>
          <div className="seller-queue-actions"><button disabled={adminDecisionBusy!==null} onClick={()=>void moderateListing(item.id,"published")}>Publish</button><button disabled={adminDecisionBusy!==null} onClick={()=>void moderateListing(item.id,"rejected")}>Reject</button>{["business_directory_entries","physical_products"].includes(adminModerationTable)&&<button disabled={adminDecisionBusy!==null} onClick={()=>void moderateListing(item.id,"suspended")}>Suspend</button>}</div>
        </article>)}
      </section>}
            {userEmail && isAdmin && (section === "Orders & Payments" || section === "Refunds & Payouts") && <section className="panel admin-operations-panel">
        <span className="eyebrow">ADMIN · LIVE WORK QUEUES</span><h2>Payments, refunds, payouts & orders</h2>
        {adminQueuesNotice && <div className="auth-message" role="status">{adminQueuesNotice}</div>}
        <div className="auth-form">
          <label>Decision reason (required)<input value={adminDecisionReason} onChange={(event)=>setAdminDecisionReason(event.target.value)} minLength={5} maxLength={1000} placeholder="Write the verification or rejection reason"/></label>
          <label>Payment proof URL (required only when marking payout as paid)<input type="url" value={adminPayoutProof} onChange={(event)=>setAdminPayoutProof(event.target.value)} placeholder="https://…"/></label>
          <label>Refund provider reference<input value={adminRefundProviderReference} onChange={(event)=>setAdminRefundProviderReference(event.target.value)} maxLength={200} placeholder="Provider transaction reference"/></label>
          <label>Refund proof URL<input type="url" value={adminRefundProof} onChange={(event)=>setAdminRefundProof(event.target.value)} placeholder="https://…"/></label>
        </div>
        <label className="verification-confirmation"><input type="checkbox" checked={adminPaymentReceiptVerified} onChange={(event)=>setAdminPaymentReceiptVerified(event.target.checked)}/> I independently verified the money was received in the correct bKash/Rocket/Nagad account and the Transaction ID and amount match.</label>
        <h3>Submitted payments ({adminPayments.length})</h3>
        {adminPayments.length===0?<p>No submitted payments awaiting review.</p>:adminPayments.map(item=><article className="seller-queue-item" key={item.id}>
          <div><strong>৳{(item.amount_paisa/100).toFixed(2)} · {item.provider==="manual_bkash"?"bKash Send Money":item.provider==="manual_rocket"?"Rocket Send Money":item.provider==="manual_nagad"?"Nagad Send Money":item.provider}</strong><small>Order {item.order_id} · Transaction ID: {item.provider_reference || "Not supplied"} · {item.evidence_submitted?"Customer submitted a payment claim":"No payment claim"}</small></div>
          <div className="seller-queue-actions"><button disabled={adminDecisionBusy!==null} onClick={()=>void reviewAdminFinanceItem("payment",item.id,"approved")}>Approve</button><button disabled={adminDecisionBusy!==null} onClick={()=>void reviewAdminFinanceItem("payment",item.id,"rejected")}>Reject</button></div>
        </article>)}
        <h3>Refund requests ({adminRefunds.length})</h3>
        {adminRefunds.length===0?<p>No open refund requests.</p>:adminRefunds.map(item=><article className="seller-queue-item" key={item.id}>
          <div><strong>৳{(item.amount_paisa/100).toFixed(2)} · {item.status}</strong><small>Payment {item.payment_id} · {item.reason}</small></div>
          <div className="seller-queue-actions"><button disabled={adminDecisionBusy!==null || item.status!=="requested"} onClick={()=>void reviewAdminFinanceItem("refund",item.id,"approved")}>Approve</button><button disabled={adminDecisionBusy!==null || item.status!=="requested"} onClick={()=>void reviewAdminFinanceItem("refund",item.id,"rejected")}>Reject</button><button disabled={adminDecisionBusy!==null || !["approved","processing"].includes(item.status)} onClick={()=>void completeAdminRefund(item.id)}>Record provider-confirmed completion</button></div>
        </article>)}
        <h3>Seller payouts ({adminPayouts.length})</h3>
        {adminPayouts.length===0?<p>No open seller payouts.</p>:adminPayouts.map(item=><article className="seller-queue-item" key={item.id}>
          <div><strong>৳{(item.amount_paisa/100).toFixed(2)} · {item.status}</strong><small>{item.method} · {item.destination_masked} · Seller {item.seller_id}</small></div>
          <div className="seller-queue-actions"><button disabled={adminDecisionBusy!==null || !["requested","under_review"].includes(item.status)} onClick={()=>void reviewAdminFinanceItem("payout",item.id,"approved")}>Approve</button><button disabled={adminDecisionBusy!==null || !["requested","under_review"].includes(item.status)} onClick={()=>void reviewAdminFinanceItem("payout",item.id,"rejected")}>Reject</button><button disabled={adminDecisionBusy!==null || !["approved","processing"].includes(item.status)} onClick={()=>void reviewAdminFinanceItem("payout",item.id,"paid")}>Mark paid</button></div>
        </article>)}
        <h3>Recent orders ({adminOrders.length})</h3>
        {adminOrders.length===0?<p>No orders found.</p>:adminOrders.map(item=><article className="seller-queue-item" key={item.id}>
          <div><strong>{item.order_number} · {item.feature_key.replaceAll("_"," ")}</strong><small>{item.status} · {new Date(item.created_at).toLocaleString()}</small></div><strong>৳{(item.total_paisa/100).toFixed(2)} {item.currency}</strong>
        </article>)}
      </section>}
            {userEmail && isAdmin && section === "Audit & Security" && <section className="panel admin-audit-panel">
        <span className="eyebrow">ADMIN · AUDIT & SECURITY</span><h2>Recent audit activity</h2>
        {auditLogsNotice && <div className="auth-message" role="status">{auditLogsNotice}</div>}
        {recentAuditLogs.length === 0 ? <p>No audit entries available for this account.</p> : recentAuditLogs.map((entry) => <article className="seller-queue-item" key={entry.id}>
          <div><strong>{entry.action}</strong><small>{entry.entity_type} · {entry.entity_id || "System"} · {new Date(entry.created_at).toLocaleString()}</small></div>
        </article>)}
      </section>}
      {section === "Overview" && <><section className="welcome"><div><span className="eyebrow">ONE PLATFORM · 18 REVENUE STREAMS</span><h2>Build, manage and grow<br/>your legal income.</h2><p>One secure place for customers, sellers and administrators.</p></div><div className="welcome-stat"><strong>18</strong><span>approved income features</span></div></section>
      <section className="metric-grid">
        <article className="metric"><span>Income features</span><strong>18</strong><small>Approved platform scope</small></article>
        <article className="metric"><span>Database foundation</span><strong>In progress</strong><small>Core and domain migrations drafted</small></article>
        <article className="metric"><span>Payment activation</span><strong>Not enabled</strong><small>Requires verified provider and approval</small></article>
      </section>
      <section className="panel"><div className="panel-head"><div><span className="eyebrow">PLATFORM CATALOG</span><h2>18 income features</h2></div><span className="muted">Feature availability is controlled by Admin</span></div><div className="feature-grid">{features.map((feature, i) => <div className="feature" key={feature}><span className="feature-no">{String(i+1).padStart(2,"0")}</span><strong>{feature}</strong><span className="feature-state">Planned</span></div>)}</div></section>
      <section className="panel next-panel"><div><span className="eyebrow">NEXT DELIVERY</span><h2>{isAdmin ? "Administration & controls" : isSeller ? "Seller workspace" : "Customer workspace"}</h2><p>{isAdmin ? "Moderation, payment review, accounting, payouts, reports and audit history." : isSeller ? "Manage listings, fulfil orders, review statements and request payouts." : "Discover products and services, track orders and manage digital purchases."}</p></div><span className="tag">Role-based access</span></section>
      </>}
      <footer> TakiyaHub · Private beta foundation · Financial actions remain disabled until server-side controls are verified.</footer>
    </main>
  </div>;
}

ReactDOM.createRoot(document.getElementById("root")!).render(<React.StrictMode><App /></React.StrictMode>);