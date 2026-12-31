import { useCallback, useEffect, useMemo, useState } from 'react';
import type { FormEvent, ReactNode } from 'react';
import { createClient, type SupabaseClient, type User } from '@supabase/supabase-js';
import {
  Activity, AlertCircle, ArrowUpRight, BadgeCheck, Ban,
  CarFront, CheckCircle2, ChevronDown, CircleDollarSign,
  ClipboardList, Clock3, FileCheck2, Globe2,
  LayoutDashboard, LifeBuoy, LogOut, MapPinned, Menu, Plus, RefreshCw,
  Search, Settings, ShieldCheck, SlidersHorizontal, Users, X, Zap,
} from 'lucide-react';

type Row = Record<string, any>;
type Page = 'overview' | 'coverage' | 'services' | 'drivers' | 'rides' | 'riders' | 'settings';
const env = import.meta.env as Record<string, string | undefined>;
const supabaseUrl = env.VITE_SUPABASE_URL;
const supabaseAnonKey = env.VITE_SUPABASE_ANON_KEY;
const db: SupabaseClient | null = supabaseUrl && supabaseAnonKey
  ? createClient(supabaseUrl, supabaseAnonKey, { auth: { persistSession: true, autoRefreshToken: true } })
  : null;

const nav = [
  { id: 'overview', label: 'Overview', icon: LayoutDashboard, group: 'WORKSPACE' },
  { id: 'rides', label: 'Ride operations', icon: Activity, group: 'WORKSPACE' },
  { id: 'drivers', label: 'Drivers', icon: CarFront, group: 'WORKSPACE' },
  { id: 'riders', label: 'Riders', icon: Users, group: 'WORKSPACE' },
  { id: 'coverage', label: 'Service coverage', icon: MapPinned, group: 'CONFIGURATION' },
  { id: 'services', label: 'Trips & pricing', icon: SlidersHorizontal, group: 'CONFIGURATION' },
  { id: 'settings', label: 'Platform settings', icon: Settings, group: 'SYSTEM' },
] as const;

const money = (amount: unknown, currency = 'ZAR') =>
  new Intl.NumberFormat('en-ZA', { style: 'currency', currency, maximumFractionDigits: 2 }).format(Number(amount ?? 0));
const dateTime = (value: unknown) => value ? new Date(String(value)).toLocaleString() : '—';
const shortDate = (value: unknown) => value ? new Date(String(value)).toLocaleDateString() : '—';
const initials = (name: string) => name.split(' ').filter(Boolean).slice(0, 2).map(x => x[0]).join('').toUpperCase() || 'S';

function App() {
  const [user, setUser] = useState<User | null>(null);
  const [authReady, setAuthReady] = useState(false);
  const [adminAllowed, setAdminAllowed] = useState(false);
  const [page, setPage] = useState<Page>('overview');
  const [data, setData] = useState<Row[]>([]);
  const [extra, setExtra] = useState<Row[]>([]);
  const [third, setThird] = useState<Row[]>([]);
  const [loading, setLoading] = useState(false);
  const [busy, setBusy] = useState(false);
  const [notice, setNotice] = useState<{ type: 'success' | 'error'; text: string } | null>(null);
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [loginError, setLoginError] = useState('');
  const [authView, setAuthView] = useState<'login' | 'forgot' | 'reset'>(
    window.location.pathname.replace(/\/+$/, '') === '/reset-password' ? 'reset' : 'login',
  );
  const [recoveryReady, setRecoveryReady] = useState(false);
  const [resetEmail, setResetEmail] = useState('');
  const [newPassword, setNewPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const [authMessage, setAuthMessage] = useState('');
  const [authError, setAuthError] = useState('');
  const [mobileNav, setMobileNav] = useState(false);
  const [query, setQuery] = useState('');
  const [selectedDriver, setSelectedDriver] = useState<Row | null>(null);
  const [market, setMarket] = useState({ city: '', code: '', currency: 'USD', lat: '', lng: '', radius: '5' });
  const [zoneArea, setZoneArea] = useState('');
  const [serviceArea, setServiceArea] = useState('');
  const [zoneForm, setZoneForm] = useState({ name: '', code: '', lat: '', lng: '', radius: '5' });
  const [serviceForm, setServiceForm] = useState({ name: '', code: '', category: 'solo', base: '25', perKm: '0', minimum: '25' });

  const activeTitle = nav.find(item => item.id === page)?.label ?? 'Overview';
  const toast = (type: 'success' | 'error', text: string) => {
    setNotice({ type, text });
    window.setTimeout(() => setNotice(null), 5000);
  };

  const verifyAdmin = useCallback(async (currentUser: User | null) => {
    if (!db || !currentUser) { setAdminAllowed(false); return; }
    const { data: roles, error } = await db.from('user_roles').select('role').eq('user_id', currentUser.id);
    if (error) { setAdminAllowed(false); toast('error', error.message); return; }
    const allowed = (roles ?? []).some((row: Row) => row.role === 'admin' || row.role === 'super_admin');
    setAdminAllowed(allowed);
    if (!allowed) await db.auth.signOut();
  }, []);

  useEffect(() => {
    if (!db) { setAuthReady(true); return; }
    db.auth.getSession().then(async ({ data: session }) => {
      const currentSession = session.session;
      setUser(currentSession?.user ?? null);
      const hash = new URLSearchParams(window.location.hash.replace(/^#/, ''));
      if (
        window.location.pathname.replace(/\/+$/, '') === '/reset-password' &&
        currentSession &&
        hash.get('type') === 'recovery'
      ) {
        setRecoveryReady(true);
        setAuthView('reset');
      }
      await verifyAdmin(currentSession?.user ?? null);
      setAuthReady(true);
    });
    const { data: listener } = db.auth.onAuthStateChange((event, session) => {
      const nextUser = session?.user ?? null;
      if (event === 'PASSWORD_RECOVERY') {
        setRecoveryReady(true);
        setAuthView('reset');
        setAuthError('');
        setAuthMessage('');
        window.history.replaceState({}, document.title, '/reset-password');
      }
      setUser(nextUser);
      if (!nextUser) setAdminAllowed(false);
      else window.setTimeout(() => { void verifyAdmin(nextUser); }, 0);
    });
    return () => listener.subscription.unsubscribe();
  }, [verifyAdmin]);

  const load = useCallback(async () => {
    if (!db || !user || !adminAllowed) return;
    setLoading(true);
    try {
      if (page === 'overview') {
        const [overview, bookings, pending] = await Promise.all([
          db.from('v_admin_overview').select('*').single(),
          db.from('v_booking_detail').select('*').order('requested_at', { ascending: false }).limit(7),
          db.from('driver_profiles').select('id,full_name,phone,status,created_at').eq('status', 'pending').order('created_at', { ascending: false }).limit(5),
        ]);
        if (overview.error) throw overview.error;
        if (bookings.error) throw bookings.error;
        if (pending.error) throw pending.error;
        setData([overview.data as Row]); setExtra((bookings.data ?? []) as Row[]); setThird((pending.data ?? []) as Row[]);
      } else if (page === 'coverage') {
        const [areas, zones, services] = await Promise.all([
          db.from('service_areas').select('*').order('name'),
          db.from('service_zones').select('*').order('name'),
          db.from('services').select('id,service_area_id,is_active').order('sort_order'),
        ]);
        if (areas.error) throw areas.error; if (zones.error) throw zones.error; if (services.error) throw services.error;
        setData((areas.data ?? []) as Row[]); setExtra((zones.data ?? []) as Row[]); setThird((services.data ?? []) as Row[]);
      } else if (page === 'services') {
        const [services, rules, areas] = await Promise.all([
          db.from('services').select('*').order('sort_order'),
          db.from('pricing_rules').select('*').is('effective_to', null).order('effective_from', { ascending: false }),
          db.from('service_areas').select('id,name,code,currency_code,is_active').order('name'),
        ]);
        if (services.error) throw services.error; if (rules.error) throw rules.error; if (areas.error) throw areas.error;
        setData((services.data ?? []) as Row[]); setExtra((rules.data ?? []) as Row[]); setThird((areas.data ?? []) as Row[]);
      } else if (page === 'drivers') {
        const [drivers, docs, vehicles] = await Promise.all([
          db.from('driver_profiles').select('*').order('created_at', { ascending: false }).limit(250),
          db.from('driver_documents').select('id,driver_id,doc_type,status,rejection_reason,storage_path,created_at').order('created_at', { ascending: false }).limit(300),
          db.from('vehicles').select('id,driver_id,make,model,registration,is_verified,is_active,seats,created_at').order('created_at', { ascending: false }).limit(250),
        ]);
        if (drivers.error) throw drivers.error; if (docs.error) throw docs.error; if (vehicles.error) throw vehicles.error;
        setData((drivers.data ?? []) as Row[]); setExtra((docs.data ?? []) as Row[]); setThird((vehicles.data ?? []) as Row[]);
      } else if (page === 'rides') {
        const [rides, drivers] = await Promise.all([
          db.from('v_booking_detail').select('*').order('requested_at', { ascending: false }).limit(250),
          db.from('driver_profiles').select('id,full_name,phone,status,is_available,service_area_id').eq('status', 'approved').eq('is_available', true).order('full_name'),
        ]);
        if (rides.error) throw rides.error; if (drivers.error) throw drivers.error;
        setData((rides.data ?? []) as Row[]); setExtra((drivers.data ?? []) as Row[]); setThird([]);
      } else if (page === 'riders') {
        const { data: riders, error } = await db.from('profiles').select('id,full_name,phone,email,is_suspended,created_at,user_roles(role)').order('created_at', { ascending: false }).limit(300);
        if (error) throw error;
        setData((riders ?? []).filter((r: Row) => !(r.user_roles ?? []).some((x: Row) => ['admin', 'super_admin'].includes(x.role))) as Row[]);
        setExtra([]); setThird([]);
      } else if (page === 'settings') {
        const [settings, audit] = await Promise.all([
          db.from('platform_settings').select('*').order('key'),
          db.from('administrator_audit_logs').select('*').order('created_at', { ascending: false }).limit(60),
        ]);
        if (settings.error) throw settings.error; if (audit.error) throw audit.error;
        setData((settings.data ?? []) as Row[]); setExtra((audit.data ?? []) as Row[]); setThird([]);
      }
    } catch (error) {
      toast('error', error instanceof Error ? error.message : 'Could not load this section.');
    } finally { setLoading(false); }
  }, [user, adminAllowed, page]);

  useEffect(() => { void load(); }, [load]);

  useEffect(() => {
    if (!db || !user || !adminAllowed) return;
    const channel = db.channel('slide-admin-live')
      .on('postgres_changes', { event: '*', schema: 'public', table: 'bookings' }, () => { if (page === 'rides' || page === 'overview') void load(); })
      .on('postgres_changes', { event: '*', schema: 'public', table: 'driver_profiles' }, () => { if (page === 'drivers' || page === 'overview') void load(); })
      .subscribe();
    return () => { void db.removeChannel(channel); };
  }, [user, adminAllowed, page, load]);

  const signIn = async (event: FormEvent) => {
    event.preventDefault(); setLoginError('');
    if (!db) return;
    setBusy(true);
    try {
      const { error } = await db.auth.signInWithPassword({ email: email.trim(), password });
      if (error) setLoginError(error.message);
    } finally { setBusy(false); }
  };

  const sendAdminPasswordReset = async (event: FormEvent) => {
    event.preventDefault();
    if (!db) return;
    setBusy(true); setAuthError(''); setAuthMessage('');
    try {
      const redirectTo = new URL('/reset-password', window.location.origin).toString();
      const { error } = await db.auth.resetPasswordForEmail(resetEmail.trim(), { redirectTo });
      if (error) throw error;
      setAuthMessage('If an administrator account exists for this email, a password reset link has been sent. Open it on this website to choose a new password.');
    } catch (error) {
      setAuthError(error instanceof Error ? error.message : 'Could not send the reset email. Please try again.');
    } finally { setBusy(false); }
  };

  const saveAdminPassword = async (event: FormEvent) => {
    event.preventDefault();
    setAuthError(''); setAuthMessage('');
    if (newPassword.length < 8) { setAuthError('Use at least 8 characters for your new password.'); return; }
    if (newPassword !== confirmPassword) { setAuthError('The passwords do not match.'); return; }
    if (!db || !recoveryReady) { setAuthError('This reset link is invalid or expired. Request a new password reset email.'); return; }
    setBusy(true);
    try {
      const { error } = await db.auth.updateUser({ password: newPassword });
      if (error) throw error;
      await db.auth.signOut();
      setUser(null); setAdminAllowed(false); setRecoveryReady(false);
      setNewPassword(''); setConfirmPassword('');
      setAuthView('login');
      window.history.replaceState({}, document.title, '/');
      setAuthMessage('Your administrator password has been updated. Sign in with your new password.');
    } catch (error) {
      setAuthError(error instanceof Error ? error.message : 'Could not update the password. Request a fresh reset link and try again.');
    } finally { setBusy(false); }
  };

  const signOut = async () => { if (db) await db.auth.signOut(); setUser(null); setAdminAllowed(false); };

  const mutate = async (label: string, action: () => Promise<{ error?: { message: string } | null } | void>) => {
    setBusy(true);
    try {
      const result = await action();
      if (result && 'error' in result && result.error) throw new Error(result.error.message);
      toast('success', label); await load(); return true;
    } catch (error) { toast('error', error instanceof Error ? error.message : 'Action failed.'); return false; }
    finally { setBusy(false); }
  };

  const updateArea = (area: Row) => mutate('Service area updated.', async () => db!.rpc('admin_set_service_area_active', { p_service_area_id: area.id, p_is_active: !area.is_active }));
  const initializeLaunch = () => mutate('Beitbridge launch defaults checked and missing configuration created.', async () => db!.rpc('admin_initialize_beitbridge_launch'));
  const updateZone = (zone: Row) => mutate('Coverage zone updated.', async () => db!.rpc('admin_upsert_service_zone', { p_zone_id: zone.id, p_service_area_id: zone.service_area_id, p_code: zone.code, p_name: zone.name, p_centre_lat: zone.centre_lat, p_centre_lng: zone.centre_lng, p_radius_km: zone.radius_km, p_is_active: !zone.is_active }));
  const editZone = (zone: Row) => {
    const lat = window.prompt('Zone centre latitude', String(zone.centre_lat)); if (lat === null) return;
    const lng = window.prompt('Zone centre longitude', String(zone.centre_lng)); if (lng === null) return;
    const radius = window.prompt('Zone radius in kilometres', String(zone.radius_km)); if (radius === null) return;
    void mutate('Coverage zone boundaries updated.', async () => db!.rpc('admin_upsert_service_zone', { p_zone_id: zone.id, p_service_area_id: zone.service_area_id, p_code: zone.code, p_name: zone.name, p_centre_lat: Number(lat), p_centre_lng: Number(lng), p_radius_km: Number(radius), p_is_active: zone.is_active }));
  };
  const updateService = (service: Row) => mutate('Trip service updated.', async () => db!.rpc('admin_set_service_active', { p_service_id: service.id, p_is_active: !service.is_active }));
  const setDriverStatus = (driver: Row, status: string) => mutate('Driver status changed to ' + status + '.', async () => db!.rpc('admin_set_driver_status', { p_driver_id: driver.id, p_status: status, p_reason: status === 'rejected' || status === 'suspended' ? window.prompt('Reason for this decision?') || 'Reviewed by SLIDE operations' : null }));
  const reviewDocument = (doc: Row, status: 'approved' | 'rejected') => mutate('Document marked ' + status + '.', async () => db!.rpc('admin_review_document', { p_document_id: doc.id, p_status: status, p_reason: status === 'rejected' ? window.prompt('Reason for rejection?') || 'Document not accepted' : null }));
  const verifyVehicle = (vehicle: Row, verified: boolean) => mutate('Vehicle verification updated.', async () => db!.rpc('admin_verify_vehicle', { p_vehicle_id: vehicle.id, p_verified: verified }));
  const suspendRider = (rider: Row, suspended: boolean) => mutate(suspended ? 'Rider suspended.' : 'Rider reactivated.', async () => db!.rpc('admin_suspend_rider', { p_user_id: rider.id, p_suspended: suspended, p_reason: suspended ? window.prompt('Reason for suspension?') || 'Operations review' : null }));
  const viewDocument = async (doc: Row) => {
    const tab = window.open('about:blank', '_blank');
    if (!tab) { toast('error', 'Allow pop-ups to view this private document.'); return; }
    const { data: signed, error } = await db!.storage.from('driver-documents').createSignedUrl(doc.storage_path, 300);
    if (error || !signed?.signedUrl) { tab.close(); toast('error', error?.message || 'Could not open document.'); return; }
    tab.location.href = signed.signedUrl;
  };
  const assignDriver = (booking: Row) => {
    const eligible = extra.filter(d => d.service_area_id === booking.service_area_id);
    const selected = window.prompt('Enter the driver number:\n' + eligible.map((d, i) => (i + 1) + '. ' + d.full_name).join('\n'));
    if (!selected) return;
    const driver = eligible[Number(selected) - 1];
    if (!driver) { toast('error', 'Invalid driver selection.'); return; }
    void mutate('Driver assigned.', async () => db!.rpc('admin_assign_driver', { p_booking_id: booking.id, p_driver_id: driver.id }));
  };
  const cancelRide = (booking: Row) => {
    if (!window.confirm('Cancel ride ' + booking.reference + '?')) return;
    void mutate('Ride cancelled.', async () => db!.rpc('cancel_booking', { p_booking_id: booking.id, p_reason: 'Cancelled by SLIDE administrator' }));
  };
  const updateSetting = (key: string, raw: string) => {
    let value: unknown = raw;
    if (['dispatch_radius_km', 'dispatch_accept_timeout_seconds', 'dispatch_max_offers', 'fare_quote_ttl_seconds', 'commission_max_percent'].includes(key)) value = Number(raw);
    void mutate('Setting saved.', async () => db!.rpc('admin_update_setting', { p_key: key, p_value: value }));
  };
  const addMarket = async (event: FormEvent) => {
    event.preventDefault();
    const saved = await mutate('Service area and initial zone created. Add a priced service before taking bookings.', async () =>
      db!.rpc('admin_create_service_area', {
        p_code: market.code.trim().toLowerCase(), p_city: market.city.trim(), p_currency: market.currency,
        p_lat: Number(market.lat), p_lng: Number(market.lng), p_radius: Number(market.radius)
      }));
    if (saved) setMarket({ city: '', code: '', currency: market.currency, lat: '', lng: '', radius: '5' });
  };
  const addZone = async (event: FormEvent) => {
    event.preventDefault();
    const area = data.find(a => a.id === zoneArea);
    if (!area) { toast('error', 'Choose a service area.'); return; }
    const saved = await mutate('Coverage zone added.', async () => db!.rpc('admin_upsert_service_zone', {
      p_zone_id: null, p_service_area_id: area.id,
      p_name: zoneForm.name.trim(), p_code: zoneForm.code.trim().toLowerCase().replace(/[^a-z0-9]+/g, '_'),
      p_centre_lat: Number(zoneForm.lat), p_centre_lng: Number(zoneForm.lng),
      p_radius_km: Number(zoneForm.radius), p_is_active: true,
    }));
    if (saved) setZoneForm({ name: '', code: '', lat: '', lng: '', radius: '5' });
  };
  const addService = async (event: FormEvent) => {
    event.preventDefault();
    const area = third.find(a => a.id === serviceArea && a.is_active);
    if (!area) { toast('error', 'Choose an active service area first.'); return; }
    setBusy(true);
    try {
      const code = serviceForm.code.trim().toLowerCase().replace(/[^a-z0-9]+/g, '_');
      const { error } = await db!.rpc('admin_create_passenger_service', {
        p_service_area_id: area.id, p_code: code, p_name: serviceForm.name.trim(),
        p_category: serviceForm.category, p_base_fare: Number(serviceForm.base),
        p_per_km_rate: Number(serviceForm.perKm), p_minimum_fare: Number(serviceForm.minimum),
      });
      if (error) throw error;
      toast('success', 'Passenger trip service created, priced and activated.');
      setServiceForm({ name: '', code: '', category: 'solo', base: '25', perKm: '0', minimum: '25' });
      await load();
    } catch (error) { toast('error', error instanceof Error ? error.message : 'Could not create trip service.'); }
    finally { setBusy(false); }
  };
  const savePricing = (serviceId: string, base: string, perKm: string, minimum: string) => mutate('New pricing version saved.', async () => db!.rpc('admin_upsert_pricing_rule', {
    p_service_id: serviceId, p_base_fare: Number(base), p_per_km_rate: Number(perKm), p_minimum_fare: Number(minimum), p_notes: 'Updated from SLIDE Admin web',
  }));

  const overview = data[0] ?? {};
  const filteredDrivers = useMemo(() => data.filter(d => [d.full_name, d.phone].join(' ').toLowerCase().includes(query.toLowerCase())), [data, query]);
  const filteredRides = useMemo(() => data.filter(r => [r.reference, r.rider_name, r.driver_name, r.pickup_address, r.dropoff_address].join(' ').toLowerCase().includes(query.toLowerCase())), [data, query]);

  if (!authReady) return <div className="boot"><img className="brand-mark" alt="" src={import.meta.env.BASE_URL + "slide-icon.png"}/><span>Loading SLIDE operations…</span></div>;
  if (!db) return <div className="setup-screen"><div className="login-card"><div className="brand-lockup"><img className="brand-mark" alt="" src={import.meta.env.BASE_URL + "slide-icon.png"}/><div><b>SLIDE</b><span>ADMINISTRATION</span></div></div><div className="setup-icon"><AlertCircle /></div><h1>Connect your Supabase project</h1><p>Add <code>VITE_SUPABASE_URL</code> and <code>VITE_SUPABASE_ANON_KEY</code> to <code>admin-web/.env.local</code>. Never use the service-role key in this browser app.</p><a className="button primary full" href="https://github.com/mobp255-hue/SLIDER03">Open SLIDER03 on GitHub</a></div></div>;
  if (authView !== 'login' || !user || !adminAllowed) return <div className="login-screen"><div className="login-card"><div className="brand-lockup"><img className="brand-mark" alt="" src={import.meta.env.BASE_URL + "slide-icon.png"}/><div><b>SLIDE</b><span>ADMINISTRATION</span></div></div>{authView === 'forgot' ? <><div className="login-kicker">ACCOUNT RECOVERY</div><h1>Reset your password.</h1><p>Enter your administrator email. The secure link will return to this SLIDE Admin website.</p><form onSubmit={sendAdminPasswordReset} className="login-form"><label>Email address<input type="email" value={resetEmail} onChange={e => setResetEmail(e.target.value)} placeholder="admin@example.com" required autoComplete="email" /></label>{authError && <div className="inline-error"><AlertCircle size={16}/>{authError}</div>}{authMessage && <div className="auth-success">{authMessage}</div>}<button className="button primary full" disabled={busy}>{busy ? 'Sending link…' : 'Send reset link'}</button></form><button type="button" className="auth-link" onClick={() => { setAuthView('login'); setAuthError(''); setAuthMessage(''); }}>← Back to administrator sign in</button></> : authView === 'reset' ? <><div className="login-kicker">SECURE ACCOUNT RECOVERY</div><h1>Choose a new password.</h1><p>{recoveryReady ? 'Set a new password for your SLIDE administrator account.' : 'Open the password reset link from your email on this website. If it has expired, request a new one.'}</p>{recoveryReady ? <form onSubmit={saveAdminPassword} className="login-form"><label>New password<input type="password" value={newPassword} onChange={e => setNewPassword(e.target.value)} minLength={8} required autoComplete="new-password" /></label><label>Confirm new password<input type="password" value={confirmPassword} onChange={e => setConfirmPassword(e.target.value)} minLength={8} required autoComplete="new-password" /></label>{authError && <div className="inline-error"><AlertCircle size={16}/>{authError}</div>}<button className="button primary full" disabled={busy}>{busy ? 'Updating password…' : 'Update administrator password'}</button></form> : <>{authError && <div className="inline-error"><AlertCircle size={16}/>{authError}</div>}<button className="button primary full" onClick={() => { setAuthView('forgot'); setAuthError(''); }}>Request a new reset link</button></>}<button type="button" className="auth-link" onClick={() => { setAuthView('login'); setRecoveryReady(false); setAuthError(''); window.history.replaceState({}, document.title, '/'); }}>← Back to sign in</button></> : <><div className="login-kicker">SLIDE OPERATIONS</div><h1>Welcome back.</h1><p>Sign in with an authorised SLIDE administrator account.</p><form onSubmit={signIn} className="login-form"><label>Email address<input type="email" value={email} onChange={e => setEmail(e.target.value)} placeholder="admin@example.com" required autoComplete="username" /></label><label>Password<input type="password" value={password} onChange={e => setPassword(e.target.value)} placeholder="Your password" required autoComplete="current-password" /></label>{loginError && <div className="inline-error"><AlertCircle size={16}/>{loginError}</div>}<button className="button primary full" disabled={busy}>{busy ? 'Signing in…' : 'Sign in to SLIDE'} <span>→</span></button></form><button type="button" className="auth-link forgot-link" onClick={() => { setResetEmail(email); setAuthView('forgot'); setAuthError(''); setAuthMessage(''); }}>Forgot administrator password?</button>{authMessage && <div className="auth-success">{authMessage}</div>}<div className="login-foot"><ShieldCheck size={15}/> Protected by Supabase authentication and admin role checks.</div></>}</div><div className="login-aside"><div className="aside-orbit orbit-one"/><div className="aside-orbit orbit-two"/><div className="aside-content"><div className="eyebrow">MOVE YOUR CITY FORWARD</div><h2>Every ride.<br/><em>Under control.</em></h2><p>One operations workspace for Zimbabwe’s passenger ride network.</p><div className="aside-stat"><span className="pulse-dot"/> LIVE OPERATIONS <span>ZIMBABWE</span></div></div></div></div>;

  return <div className="app-shell">
    <aside className={'sidebar ' + (mobileNav ? 'mobile-open' : '')}>
      <div className="side-brand"><img className="brand-mark" alt="" src={import.meta.env.BASE_URL + "slide-icon.png"}/><div><b>SLIDE</b><span>OPERATIONS</span></div><button className="icon-button mobile-close" onClick={() => setMobileNav(false)} aria-label="Close menu"><X/></button></div>
      <div className="workspace-chip"><span className="pulse-dot"/><span>ALL MARKETS</span><ChevronDown size={14}/></div>
      {['WORKSPACE','CONFIGURATION','SYSTEM'].map(group => <div className="nav-group" key={group}><div className="nav-label">{group}</div>{nav.filter(item => item.group === group).map(item => <button key={item.id} className={'nav-item ' + (page === item.id ? 'active' : '')} onClick={() => { setPage(item.id); setMobileNav(false); setQuery(''); }}><item.icon size={18}/><span>{item.label}</span></button>)}</div>)}
      <div className="sidebar-bottom"><div className="help-card"><div className="help-icon"><LifeBuoy size={17}/></div><b>Need a hand?</b><span>Operations support</span><a href="mailto:support@slide.co.zw">Contact support ↗</a></div><div className="user-card"><div className="avatar">{initials(user.email ?? 'Admin')}</div><div className="user-meta"><b>{user.email?.split('@')[0]}</b><span>Administrator</span></div><button className="icon-button" onClick={signOut} title="Sign out"><LogOut size={17}/></button></div></div>
    </aside>
    {mobileNav && <button className="scrim" onClick={() => setMobileNav(false)} aria-label="Close navigation"/>}
    <main className="main-area">
      <header className="topbar"><div className="top-left"><button className="icon-button mobile-menu" onClick={() => setMobileNav(true)} aria-label="Open menu"><Menu/></button><div className="breadcrumb">SLIDE <span>/</span> <b>{activeTitle}</b></div></div><div className="top-actions"><div className="live-pill"><span className="pulse-dot"/> SYSTEM LIVE</div><button className="icon-button" onClick={() => void load()} title="Refresh"><RefreshCw size={17}/></button><div className="top-avatar">{initials(user.email ?? 'Admin')}</div></div></header>
      <div className="page-wrap"><div className="page-heading"><div><div className="eyebrow">OPERATIONS CONTROL CENTRE</div><h1>{activeTitle}</h1><p>{page === 'overview' ? 'A live snapshot of your passenger network.' : page === 'coverage' ? 'Control where SLIDE accepts passenger pickup and drop-off requests.' : page === 'services' ? 'Configure available passenger trip services and fare rules.' : page === 'drivers' ? 'Review applications, verify documents and manage driver access.' : page === 'rides' ? 'Monitor bookings and manage driver dispatch.' : page === 'riders' ? 'View rider accounts registered on SLIDE.' : 'Manage dispatch behaviour and review administrator activity.'}</p></div><div className="heading-actions"><span className="date-chip"><Clock3 size={15}/>{new Date().toLocaleDateString('en-ZW', { weekday: 'short', day: 'numeric', month: 'short', year: 'numeric' })}</span><button className="button subtle" onClick={() => void load()}><RefreshCw size={15}/> Refresh</button></div></div>
      {loading && <div className="loading-line"><span/></div>}
      {page === 'overview' && <><div className="welcome-banner"><div><div className="eyebrow">YOUR CITY. YOUR RIDES.</div><h2>Good day, {user.email?.split('@')[0] ?? 'Administrator'}.</h2><p>Here's what's happening across all service areas today.</p></div><div className="banner-art"><div className="road-line"/><CarFront size={78}/></div><div className="banner-tag"><span className="pulse-dot"/> LAUNCH AREA ACTIVE</div></div><div className="stats-grid">
        <Stat icon={Users} label="Total riders" value={overview.total_riders} note="Riders with bookings" />
        <Stat icon={BadgeCheck} label="Approved drivers" value={overview.approved_drivers} note={(overview.registered_drivers ?? 0) + ' registered'} />
        <Stat icon={Zap} label="Drivers online" value={overview.online_drivers} note="Available for dispatch" accent />
        <Stat icon={Activity} label="Active rides" value={overview.active_bookings} note="Currently in progress" />
        <Stat icon={CheckCircle2} label="Completed trips" value={overview.completed_bookings} note="All time" />
        <Stat icon={Ban} label="Cancelled rides" value={overview.cancelled_bookings} note="All time" />
      </div><div className="overview-grid"><section className="panel"><div className="panel-head"><div><h3>Recent rides</h3><p>Latest booking activity</p></div><button className="text-action" onClick={() => setPage('rides')}>View all <ArrowUpRight size={15}/></button></div><RideTable rows={extra}/></section><section className="panel"><div className="panel-head"><div><h3>Driver applications</h3><p>Waiting for review</p></div><button className="text-action" onClick={() => setPage('drivers')}>Review <ArrowUpRight size={15}/></button></div>{third.length ? <div className="mini-list">{third.map(d => <div className="mini-row" key={d.id}><div className="avatar">{initials(d.full_name ?? 'Driver')}</div><div className="mini-meta"><b>{d.full_name}</b><span>{d.phone || 'No phone'} · {shortDate(d.created_at)}</span></div><span className="status pending">Pending</span></div>)}</div> : <Empty icon={BadgeCheck} title="No pending applications" text="New driver applications will appear here."/>}<div className="revenue-card"><div className="revenue-icon"><CircleDollarSign/></div><div><span>COMPLETED REVENUE · ZAR</span><strong>{money(overview.completed_revenue_zar)}</strong></div><div className="revenue-note"><ArrowUpRight size={14}/> Lifetime</div></div></section></div></>}
      {page === 'coverage' && <><div className="coverage-banner"><div className="coverage-map"><div className="map-grid"/><div className="map-pin"><MapPinned size={22}/></div><div className="map-ring"/></div><div className="coverage-copy"><div className="eyebrow">SERVICE COVERAGE</div><h2>Zimbabwe</h2><p>Set the pickup and drop-off boundaries for each city. Both points must be covered in the same market.</p></div></div><div className="notice-banner launch-repair"><div className="notice-icon"><ShieldCheck/></div><div><b>Beitbridge launch configuration</b><span>Restore missing Beitbridge defaults without replacing existing fares.</span></div><button className="button primary" disabled={busy} onClick={() => void initializeLaunch()}><RefreshCw size={15}/> Initialize / repair</button></div><form className="panel form-panel" onSubmit={addMarket}>
        <div className="panel-head"><div><h3>Add service area</h3><p>Creates an active market and its first circular zone. Add fares under Services next.</p></div><MapPinned size={18}/></div>
        <div className="form-grid">
          <Field label="Town or city"><input required minLength={2} maxLength={80} placeholder="Masvingo" value={market.city} onChange={e=>setMarket({...market,city:e.target.value})}/></Field>
          <Field label="Unique code"><input required pattern="[a-z][a-z0-9_]{1,39}" placeholder="masvingo" value={market.code} onChange={e=>setMarket({...market,code:e.target.value.toLowerCase()})}/></Field>
          <Field label="Base currency"><select value={market.currency} onChange={e=>setMarket({...market,currency:e.target.value})}><option>USD</option><option>ZAR</option></select></Field>
          <Field label="Centre latitude"><input required type="number" step="any" min="-90" max="90" value={market.lat} onChange={e=>setMarket({...market,lat:e.target.value})}/></Field>
          <Field label="Centre longitude"><input required type="number" step="any" min="-180" max="180" value={market.lng} onChange={e=>setMarket({...market,lng:e.target.value})}/></Field>
          <Field label="Initial radius (km)"><input required type="number" step="0.1" min="0.1" max="500" value={market.radius} onChange={e=>setMarket({...market,radius:e.target.value})}/></Field>
        </div>
        <button className="button primary" disabled={busy}><Plus size={16}/> Add service area</button>
      </form><div className="section-title"><div><h3>Service areas</h3><p>Switch a market on or off for new ride requests.</p></div></div><div className="area-grid">{data.map(area => <div className="area-card" key={area.id}><div className="area-top"><div className="area-icon"><Globe2/></div><span className={'status ' + (area.is_active ? 'approved' : 'inactive')}>{area.is_active ? 'Active' : 'Inactive'}</span></div><h3>{area.name}</h3><p>{area.city}, {area.country_code} · {area.currency_code}</p><div className="area-coords">{Number(area.centre_lat).toFixed(4)}, {Number(area.centre_lng).toFixed(4)}</div><button className={'button ' + (area.is_active ? 'danger-outline' : 'primary')} disabled={busy} onClick={() => void updateArea(area)}>{area.is_active ? 'Deactivate market' : 'Activate market'}</button></div>)}</div><div className="section-title"><div><h3>Pickup & drop-off zones</h3><p>Named coverage zones within each service area.</p></div></div><div className="panel"><div className="table-wrap"><table><thead><tr><th>ZONE</th><th>SERVICE AREA</th><th>CENTRE</th><th>RADIUS</th><th>STATUS</th><th/></tr></thead><tbody>{extra.map(zone => <tr key={zone.id}><td><b>{zone.name}</b><small>{zone.code}</small></td><td>{data.find(a => a.id === zone.service_area_id)?.name ?? '—'}</td><td>{Number(zone.centre_lat).toFixed(4)}, {Number(zone.centre_lng).toFixed(4)}</td><td>{zone.radius_km} km</td><td><span className={'status ' + (zone.is_active ? 'approved' : 'inactive')}>{zone.is_active ? 'Active' : 'Off'}</span></td><td><div className="action-row"><button className="button tiny subtle" onClick={() => editZone(zone)}>Edit</button><button className="button tiny subtle" onClick={() => void updateZone(zone)}>{zone.is_active ? 'Disable' : 'Enable'}</button></div></td></tr>)}</tbody></table>{!extra.length && <Empty icon={MapPinned} title="No zones configured" text="Add named coverage zones below."/>}</div></div><form className="panel form-panel" onSubmit={addZone}><div className="panel-head"><div><h3>Add coverage zone</h3><p>Coordinates use latitude and longitude in decimal degrees.</p></div><Plus size={18}/></div><div className="form-grid"><Field label="Service area"><select required value={zoneArea} onChange={e=>{setZoneArea(e.target.value);setZoneForm({...zoneForm,lat:'',lng:''});}}><option value="">Select area</option>{data.map(a=><option key={a.id} value={a.id}>{a.name}</option>)}</select></Field><Field label="Zone name"><input value={zoneForm.name} onChange={e => setZoneForm({...zoneForm,name:e.target.value})} placeholder="e.g. Beitbridge Central" required/></Field><Field label="Code"><input value={zoneForm.code} onChange={e => setZoneForm({...zoneForm,code:e.target.value})} placeholder="central" required/></Field><Field label="Latitude"><input type="number" step="any" value={zoneForm.lat} onChange={e => setZoneForm({...zoneForm,lat:e.target.value})} required/></Field><Field label="Longitude"><input type="number" step="any" value={zoneForm.lng} onChange={e => setZoneForm({...zoneForm,lng:e.target.value})} required/></Field><Field label="Radius (km)"><input type="number" min="0.1" step="0.1" value={zoneForm.radius} onChange={e => setZoneForm({...zoneForm,radius:e.target.value})} required/></Field></div><button className="button primary" disabled={busy}><Plus size={16}/> Add zone</button></form></>}
      {page === 'services' && <><div className="notice-banner"><div className="notice-icon"><CarFront/></div><div><b>Passenger rides only</b><span>All services shown here are passenger trip options. Delivery services are not enabled in this launch.</span></div><span className="status approved">Launch mode</span></div><div className="section-title"><div><h3>Configured trip services</h3><p>Activate services to make them available in the rider app.</p></div><span className="count-chip">{data.length} services</span></div><div className="service-grid">{data.map(service => { const rule = extra.find(r => r.service_id === service.id); const area = third.find(a => a.id === service.service_area_id); return <ServiceCard key={service.id} service={service} rule={rule} currency={area?.currency_code ?? 'ZAR'} busy={busy} onToggle={() => void updateService(service)} onSave={(base,perKm,min) => savePricing(service.id,base,perKm,min)}/>; })}</div><form className="panel form-panel" onSubmit={addService}><div className="panel-head"><div><h3>Configure a new passenger trip</h3><p>Create a service and its initial fare rule. It becomes available immediately when active.</p></div><Plus size={18}/></div><div className="form-grid"><Field label="Service area"><select required value={serviceArea} onChange={e=>setServiceArea(e.target.value)}><option value="">Select active area</option>{third.filter(a=>a.is_active).map(a=><option key={a.id} value={a.id}>{a.name} · {a.currency_code}</option>)}</select></Field><Field label="Service name"><input value={serviceForm.name} onChange={e => setServiceForm({...serviceForm,name:e.target.value})} placeholder="e.g. SOLO local" required/></Field><Field label="Service code"><input value={serviceForm.code} onChange={e => setServiceForm({...serviceForm,code:e.target.value})} placeholder="solo_local" required/></Field><Field label="Trip category"><select value={serviceForm.category} onChange={e => setServiceForm({...serviceForm,category:e.target.value})}><option value="solo">Private passenger ride</option><option value="shared">Shared passenger ride</option><option value="distance">Distance-based passenger ride</option></select></Field><Field label="Base fare (ZAR)"><input type="number" min="0" step="0.01" value={serviceForm.base} onChange={e => setServiceForm({...serviceForm,base:e.target.value})} required/></Field><Field label="Per km rate (ZAR)"><input type="number" min="0" step="0.01" value={serviceForm.perKm} onChange={e => setServiceForm({...serviceForm,perKm:e.target.value})} required/></Field><Field label="Minimum fare (ZAR)"><input type="number" min="0" step="0.01" value={serviceForm.minimum} onChange={e => setServiceForm({...serviceForm,minimum:e.target.value})} required/></Field></div><button className="button primary" disabled={busy}><Plus size={16}/> Create passenger trip</button></form></>}
      {page === 'drivers' && <><div className="toolbar"><div className="search-box"><Search size={17}/><input value={query} onChange={e => setQuery(e.target.value)} placeholder="Search drivers by name or phone…"/></div><span className="count-chip">{data.length} drivers</span></div><div className="panel"><div className="table-wrap"><table><thead><tr><th>DRIVER</th><th>STATUS</th><th>VEHICLE</th><th>TRIPS</th><th>ONLINE</th><th>ACTIONS</th></tr></thead><tbody>{filteredDrivers.map(driver => { const vehicle = third.find(v => v.driver_id === driver.id && v.is_active); const docs = extra.filter(d => d.driver_id === driver.id); return <tr key={driver.id}><td><div className="person-cell"><div className="avatar">{initials(driver.full_name ?? 'Driver')}</div><div><b>{driver.full_name}</b><small>{driver.phone || 'No phone'} · {shortDate(driver.created_at)}</small></div></div></td><td><span className={'status ' + driver.status}>{driver.status}</span></td><td>{vehicle ? <>{vehicle.make} {vehicle.model}<small>{vehicle.registration} · {vehicle.is_verified ? 'Verified' : 'Not verified'}</small></> : 'Not added'}</td><td>{driver.completed_trips ?? 0}</td><td><span className={'status ' + (driver.is_online ? 'approved' : 'inactive')}>{driver.is_online ? 'Online' : 'Offline'}</span></td><td><div className="action-row"><button className="button tiny subtle" onClick={() => setSelectedDriver(driver)}>Documents ({docs.length})</button>{vehicle && <button className="button tiny subtle" disabled={busy} onClick={() => void verifyVehicle(vehicle,!vehicle.is_verified)}>{vehicle.is_verified ? 'Revoke vehicle' : 'Verify vehicle'}</button>}{driver.status === 'pending' && <><button className="button tiny primary" disabled={busy} onClick={() => void setDriverStatus(driver,'approved')}>Approve</button><button className="button tiny danger-outline" disabled={busy} onClick={() => void setDriverStatus(driver,'rejected')}>Reject</button></>}{driver.status === 'approved' && <button className="button tiny danger-outline" disabled={busy} onClick={() => void setDriverStatus(driver,'suspended')}>Suspend</button>}{['suspended','rejected'].includes(driver.status) && <button className="button tiny primary" disabled={busy} onClick={() => void setDriverStatus(driver,'approved')}>Reactivate</button>}</div></td></tr>; })}</tbody></table>{!filteredDrivers.length && <Empty icon={CarFront} title="No drivers found" text="Driver registrations will appear here."/>}</div></div><div className="driver-note"><ShieldCheck size={17}/><span>Driver approval is enforced by Supabase. National ID, driver's licence, vehicle registration and a verified vehicle are required before approval succeeds.</span></div></>}
      {page === 'rides' && <><div className="toolbar"><div className="search-box"><Search size={17}/><input value={query} onChange={e => setQuery(e.target.value)} placeholder="Search ride reference, rider, driver or address…"/></div><span className="count-chip">{data.length} recent rides</span></div><div className="panel"><RideTable rows={filteredRides} detailed drivers={extra} onAssign={assignDriver} onCancel={cancelRide}/></div></>}
      {page === 'riders' && <><div className="toolbar"><div className="search-box"><Search size={17}/><input value={query} onChange={e => setQuery(e.target.value)} placeholder="Search rider accounts…"/></div><span className="count-chip">{data.length} riders</span></div><div className="panel"><div className="table-wrap"><table><thead><tr><th>RIDER</th><th>CONTACT</th><th>ACCOUNT</th><th>JOINED</th><th>ACTIONS</th></tr></thead><tbody>{data.filter(r => [r.full_name,r.phone,r.email].join(' ').toLowerCase().includes(query.toLowerCase())).map(r => <tr key={r.id}><td><div className="person-cell"><div className="avatar">{initials(r.full_name ?? 'Rider')}</div><div><b>{r.full_name || 'Unnamed rider'}</b><small>{r.id.slice(0,8)}…</small></div></div></td><td>{r.phone || r.email || '—'}</td><td><span className={'status ' + (r.is_suspended ? 'suspended' : 'approved')}>{r.is_suspended ? 'Suspended' : 'Active'}</span></td><td>{shortDate(r.created_at)}</td><td><button className={'button tiny ' + (r.is_suspended ? 'primary' : 'danger-outline')} onClick={() => void suspendRider(r,!r.is_suspended)}>{r.is_suspended ? 'Reactivate' : 'Suspend'}</button></td></tr>)}</tbody></table>{!data.length && <Empty icon={Users} title="No rider accounts found" text="Rider accounts will appear here."/>}</div></div></>}
      {page === 'settings' && <><div className="section-title"><div><h3>Dispatch & platform settings</h3><p>Changes are saved through the audited admin_update_setting RPC.</p></div></div><div className="settings-grid">{data.map(setting => <SettingCard key={setting.key} setting={setting} onSave={updateSetting} busy={busy}/>)}</div><div className="section-title"><div><h3>Administrator audit trail</h3><p>Recent privileged actions recorded by the backend.</p></div></div><div className="panel"><div className="table-wrap"><table><thead><tr><th>EVENT</th><th>RESOURCE</th><th>ACTOR</th><th>WHEN</th></tr></thead><tbody>{extra.map(log => <tr key={log.id}><td><b>{log.action}</b><small>{log.record_id || ''}</small></td><td>{log.table_name || log.entity_type || '—'}</td><td>{log.actor_id ? log.actor_id.slice(0,8) + '…' : 'System'}</td><td>{dateTime(log.created_at)}</td></tr>)}</tbody></table>{!extra.length && <Empty icon={ClipboardList} title="No audit events yet" text="Administrative actions will be recorded here."/>}</div></div></>}
      <footer className="page-footer"><span>SLIDE OPERATIONS · ZIMBABWE</span><span>SECURED BY SUPABASE <ShieldCheck size={13}/></span></footer>
      </div>
    </main>
    {selectedDriver && <div className="modal-backdrop" onClick={() => setSelectedDriver(null)}><div className="modal" onClick={e => e.stopPropagation()}><div className="modal-head"><div><div className="eyebrow">DRIVER VERIFICATION</div><h2>{selectedDriver.full_name}</h2><p>{selectedDriver.phone || 'No phone number'}</p></div><button className="icon-button" onClick={() => setSelectedDriver(null)} aria-label="Close"><X/></button></div><div className="doc-list">{extra.filter(d => d.driver_id === selectedDriver.id).map(doc => <div className="doc-row" key={doc.id}><div className="doc-icon"><FileCheck2/></div><div className="doc-meta"><b>{doc.doc_type.replaceAll('_',' ')}</b><span>Uploaded {shortDate(doc.created_at)}</span></div><span className={'status ' + doc.status}>{doc.status}</span><div className="action-row">{doc.storage_path && <button className="button tiny subtle" onClick={() => void viewDocument(doc)}>View file</button>}<button className="button tiny primary" onClick={() => void reviewDocument(doc,'approved')}>Approve</button><button className="button tiny danger-outline" onClick={() => void reviewDocument(doc,'rejected')}>Reject</button></div></div>)}</div><p className="modal-footnote">Document files remain private in Supabase Storage. Review status is saved to the existing driver_documents table.</p></div></div>}
    {notice && <div className={'toast ' + notice.type}><span>{notice.type === 'success' ? <CheckCircle2 size={18}/> : <AlertCircle size={18}/>}</span>{notice.text}<button onClick={() => setNotice(null)} aria-label="Dismiss"><X size={16}/></button></div>}
  </div>;
}

function Stat({ icon: Icon, label, value, note, accent = false }: { icon: any; label: string; value: unknown; note: string; accent?: boolean }) {
  return <div className={'stat-card ' + (accent ? 'stat-accent' : '')}><div className="stat-top"><span>{label}</span><div className="stat-icon"><Icon size={18}/></div></div><strong>{Number(value ?? 0).toLocaleString()}</strong><small>{note}</small></div>;
}
function Field({ label, children }: { label: string; children: ReactNode }) { return <label className="field"><span>{label}</span>{children}</label>; }
function Empty({ icon: Icon, title, text }: { icon: any; title: string; text: string }) { return <div className="empty-state"><div><Icon size={22}/></div><b>{title}</b><span>{text}</span></div>; }
function RideTable({ rows, detailed = false, drivers = [], onAssign, onCancel }: { rows: Row[]; detailed?: boolean; drivers?: Row[]; onAssign?: (row: Row) => void; onCancel?: (row: Row) => void }) {
  return <div className="table-wrap"><table><thead><tr><th>RIDE</th><th>RIDER</th><th>ROUTE</th><th>FARE</th><th>STATUS</th>{detailed && <th>ACTIONS</th>}</tr></thead><tbody>{rows.map(ride => <tr key={ride.id}><td><b>{ride.reference}</b><small>{dateTime(ride.requested_at)}</small></td><td>{ride.rider_name || '—'}<small>{ride.rider_phone || ''}</small></td><td><div className="route-cell"><span>{ride.pickup_address || 'Pickup location'}</span><i/><span>{ride.dropoff_address || 'Destination'}</span></div></td><td><b>{money(ride.fare_total,ride.currency_code || 'ZAR')}</b></td><td><span className={'status ' + ride.status}>{ride.status?.replaceAll('_',' ')}</span>{ride.driver_name && <small>{ride.driver_name}</small>}</td>{detailed && <td><div className="action-row">{['requested','searching','no_drivers'].includes(ride.status) && onAssign && <button className="button tiny primary" disabled={!drivers.some(d => d.service_area_id === ride.service_area_id)} onClick={() => onAssign(ride)}>Assign</button>}{!['completed','cancelled','expired'].includes(ride.status) && onCancel && <button className="button tiny danger-outline" onClick={() => onCancel(ride)}>Cancel</button>}</div></td>}</tr>)}</tbody></table>{!rows.length && <Empty icon={Activity} title="No rides to display" text="New passenger bookings will appear here."/>}</div>;
}
function ServiceCard({ service, rule, currency, busy, onToggle, onSave }: { service: Row; rule?: Row; currency: string; busy: boolean; onToggle: () => void; onSave: (base: string, perKm: string, minimum: string) => void }) {
  const [base,setBase] = useState(String(rule?.base_fare ?? 0));
  const [perKm,setPerKm] = useState(String(rule?.per_km_rate ?? 0));
  const [minimum,setMinimum] = useState(String(rule?.minimum_fare ?? 0));
  useEffect(() => { setBase(String(rule?.base_fare ?? 0)); setPerKm(String(rule?.per_km_rate ?? 0)); setMinimum(String(rule?.minimum_fare ?? 0)); }, [rule?.id]);
  return <div className="service-card"><div className="service-top"><div className="service-icon"><CarFront/></div><span className={'status ' + (service.is_active ? 'approved' : 'inactive')}>{service.is_active ? 'Active' : 'Disabled'}</span></div><div className="service-name"><h3>{service.name}</h3><span>{service.code}</span></div><p>{service.description || 'Passenger ride service'}</p><div className="service-tags"><span>{service.category}</span><span>Up to {service.max_passengers} passengers</span></div><div className="pricing-edit"><div className="pricing-title">FARE CONFIGURATION <span>{currency}</span></div><div className="pricing-inputs"><label>Base<input type="number" min="0" step="0.01" value={base} onChange={e => setBase(e.target.value)}/></label><label>Per km<input type="number" min="0" step="0.01" value={perKm} onChange={e => setPerKm(e.target.value)}/></label><label>Minimum<input type="number" min="0" step="0.01" value={minimum} onChange={e => setMinimum(e.target.value)}/></label></div><button className="button subtle full" disabled={busy} onClick={() => onSave(base,perKm,minimum)}>Save new fare rule</button></div><button className={'button full ' + (service.is_active ? 'danger-outline' : 'primary')} disabled={busy} onClick={onToggle}>{service.is_active ? 'Disable trip service' : 'Activate trip service'}</button></div>;
}
function SettingCard({ setting, onSave, busy }: { setting: Row; onSave: (key: string, value: string) => void; busy: boolean }) {
  const initial = typeof setting.value === 'string' ? setting.value : JSON.stringify(setting.value);
  const [value,setValue] = useState(initial.replace(/^"|"$/g,''));
  useEffect(() => setValue(initial.replace(/^"|"$/g,'')), [setting.updated_at]);
  return <div className="setting-card"><div><b>{setting.key.replaceAll('_',' ')}</b><span>{setting.description || 'Platform configuration value'}</span></div>{setting.key === 'dispatch_mode' ? <select value={value} onChange={e => setValue(e.target.value)}><option value="auto_nearest">Automatic · nearest driver</option><option value="broadcast">Broadcast to drivers</option><option value="manual">Manual assignment</option></select> : <input value={value} onChange={e => setValue(e.target.value)} aria-label={setting.key}/>}<button className="button tiny primary" disabled={busy || value === initial.replace(/^"|"$/g,'')} onClick={() => onSave(setting.key,value)}>Save</button></div>;
}

export default App;
