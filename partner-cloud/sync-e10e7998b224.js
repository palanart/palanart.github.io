/* Private, opt-in partner workspace. Only the verified Supabase account owns
 * its row. The partner ID identifies a UI profile and never grants access. */
(function () {
  "use strict";
  if (!["https://palanart.ru","https://www.palanart.ru"].includes(window.location.origin)) return;

  const url = "https://oimwiyncaxffcijqtmzf.supabase.co";
  const authKey = "palanart-partner-auth-v1", bindingKey = authKey + "-binding";
  const ttl = 2 * 60 * 60 * 1000;
  const profileFields = ["companyName","labelName","contactName","phone","city","website","telegram"];
  const collections = ["artistIds","team","artists","releases","royaltyReports","payoutRequests",
    "ledgerEntries","tickets","documents","studioBookings","notifications"];
  const privateKey = /pass(word|phrase)|local_?proof|scrypt|token|salt|hash|secret|credential|constructor|prototype|api_?key|session|authorization|^(owner|target|customer|partner|authUser)Id$/i;
  const partnerId = /^partner_[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/;
  const mail = value => String(value || "").trim().toLowerCase();
  const validRevision = n => Number.isSafeInteger(n) && n > 0;
  const error = (code,message) => ({ok:false,code,message});
  const unauthorized = () => error("unauthorized","Сеанс завершён. Войдите снова.");
  const forbidden = () => error("forbidden","Проверьте подтверждённую почту и выбранный кабинет PALANART.");
  const invalid = () => error("invalid","Проверьте данные партнёрского кабинета.");
  const unavailable = () => error("unavailable","Облачный кабинет недоступен. Проверьте соединение и повторите попытку.");
  let client, pendingSetup, setupTimer;
  const setupLifetime = 5 * 60000;

  function sdk() {
    if (client) return client;
    const config = window.PalanartAuthConfig;
    if (config?.supabaseUrl !== url || !config.supabaseAnonKey) throw unavailable();
    client = window.supabase.createClient(url,config.supabaseAnonKey,{auth:{
      storageKey:authKey, storage:window.sessionStorage, persistSession:true,
      autoRefreshToken:false, detectSessionInUrl:false
    }});
    return client;
  }

  function data(result,operation) {
    const problem = result.error;
    if (!problem) return result.data;
    if (problem.code === "PT409") {
      if (operation === "save") throw error("conflict","Кабинет изменён на другом устройстве.");
      throw error("exists","Облачный кабинет уже существует. Войдите в него. Данные не перезаписаны.");
    }
    if (problem.code === "PT400") throw invalid();
    if (problem.code === "PT403" || problem.code === "email_not_confirmed") throw forbidden();
    if (problem.code === "invalid_credentials" && operation === "signin") {
      throw error("invalid","Проверьте почту и пароль учётной записи PALANART.");
    }
    if (problem.status === 401 || result.status === 401 || problem.code === "PGRST301") throw unauthorized();
    throw unavailable();
  }

  // Keep credentials, local ownership fields and browser session state out
  // of the HTTP payload. The database also checks all row/column allowlists.
  function snapshot(profile,source,email,id) {
    if (!profile || mail(profile.email) !== email || profile.id !== id || !partnerId.test(id)) throw forbidden();
    if (!source || typeof source !== "object" || Array.isArray(source) ||
        Object.keys(source).some(key=>!collections.includes(key))) throw invalid();
    const workspace = JSON.parse(JSON.stringify(source,(key,value)=>{
      if (privateKey.test(key) || key === "__proto__") throw invalid();
      return value;
    }));
    for (const key of collections) {
      if (!(key in workspace)) workspace[key] = [];
      if (!Array.isArray(workspace[key])) throw invalid();
    }
    const partner = {id,email,createdAt:profile.createdAt,artistIds:workspace.artistIds,team:workspace.team};
    if (typeof partner.createdAt !== "string" || !Number.isFinite(Date.parse(partner.createdAt))) throw invalid();
    for (const key of profileFields) {
      const value = profile[key] ?? "";
      if (typeof value !== "string" || value.length > 1024) throw invalid();
      partner[key] = value.trim();
    }
    if (!partner.companyName) throw error("invalid","Укажите название компании.");
    partner.labelName ||= partner.companyName;
    return {partner,workspace};
  }

  async function read(columns) {
    const row = data(await sdk().from("palanart_partner_sync").select(columns).maybeSingle());
    if (!row) throw error("missing","Кабинет ещё не создан. Укажите компанию, чтобы создать его.");
    if (!validRevision(row.revision)) throw invalid();
    return row;
  }

  async function write(operation,expected,payload) {
    const revision = data(await sdk().rpc("palanart_partner_save",{p_expected:expected,p_payload:payload}),operation);
    if (revision !== expected + 1) throw unavailable();
    return {revision,payload};
  }

  async function searchDirectory(term) {
    if (term.length > 80 || /[%_*\\]/.test(term))
      throw error("invalid","Укажите имя или его часть без символов поиска.");
    let query = sdk().from("palanart_profiles_public").select("id,local_id,name,city")
      .order("name").order("id").limit(21);
    if (term) query = query.ilike("name","%"+term+"%");
    const rows = data(await query);
    if (!Array.isArray(rows)) throw unavailable();
    const artists = [];
    for (const row of rows.slice(0,20)) {
      if (!/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(row?.id) ||
          typeof row.name!=="string" || !row.name.trim()) continue;
      const profileId = typeof row.local_id === "string" && /^[a-z0-9][a-z0-9_-]{0,127}$/i.test(row.local_id)
        ? row.local_id : row.id;
      artists.push({id:"public_"+row.id, profileId, name:row.name.trim(),
        city:typeof row.city==="string" ? row.city.trim() : ""});
    }
    return {ok:true,artists,more:rows.length>20};
  }

  function clearSetup() {
    clearTimeout(setupTimer);
    pendingSetup = null;
  }

  // The email has been verified but the workspace does not exist yet.
  // Never retain the password or grant workspace access until creation succeeds.
  function startSetup(binding) {
    clearSetup();
    pendingSetup = {binding,until:Date.now()+setupLifetime};
    setupTimer = setTimeout(()=>{
      if (!pendingSetup) return;
      logout().catch(()=>{}).finally(()=>window.dispatchEvent(new Event("palanart-partner-setup-expired")));
    },setupLifetime);
    return {ok:false,code:"setup",email:binding.email};
  }

  async function logout() {
    clearSetup();
    window.sessionStorage.removeItem(bindingKey);
    try {
      data(await sdk().auth.signOut({scope:"local"}));
      return {ok:true};
    } finally {
      window.sessionStorage.removeItem(authKey);
    }
  }

  async function request(operation,body={}) {
    const signin = ["login","register"].includes(operation);
    let signedIn = false;
    try {
      if (operation === "logout") return await logout();
      if (!signin && !["session","poll","save","search"].includes(operation)) {
        return error("unsupported","Это действие доступно только в локальном кабинете.");
      }
      let binding, row, user;
      if (signin) {
        const email = mail(body.email);
        if (!email) throw invalid();
        if (body.finishSetup && operation !== "login") {
          const pending = pendingSetup;
          if (!pending || pending.until<=Date.now() || pending.binding.email!==email)
            throw error("expired","Войдите ещё раз, чтобы создать кабинет.");
          binding = pending.binding;
          const {session} = data(await sdk().auth.getSession());
          if (pending!==pendingSetup || session?.user?.id!==binding.uid ||
              !session.user.email_confirmed_at || mail(session.user.email)!==email) throw forbidden();
          clearSetup();
          signedIn = true;
        } else {
          if (!body.password || pendingSetup) throw invalid();
          const auth = data(await sdk().auth.signInWithPassword({email,password:body.password}),"signin");
          signedIn = true;
          user = auth.user;
          if (!user?.id || !user.email_confirmed_at || mail(user.email) !== email ||
              auth.session?.user?.id !== user.id) throw forbidden();
          binding = {uid:user.id, email, expiresAt:Date.now()+ttl};
        }
        if (operation === "login") {
          try { row = await read("revision,payload"); }
          catch (err) {
            if (err.code==="missing") return startSetup(binding);
            throw err;
          }
        }
        if (operation !== "login") {
          const source = {
            partner:{...body,id:"partner_"+crypto.randomUUID(),createdAt:new Date().toISOString()},workspace:{}
          };
          const payload = snapshot(source.partner,source.workspace,email,source.partner.id);
          row = await write(operation,0,payload);
        }
      } else {
        binding = JSON.parse(window.sessionStorage.getItem(bindingKey) || "null");
        if (!binding || !(binding.expiresAt > Date.now()) || binding.expiresAt > Date.now()+ttl) {
          if (binding || (!pendingSetup && window.sessionStorage.getItem(authKey))) await logout();
          throw unauthorized();
        }
        if ((operation !== "session" || body.partnerId !== undefined) && body.partnerId !== binding.id) throw forbidden();
        const {session} = data(await sdk().auth.getSession());
        if (!session) throw unauthorized();
        user = operation === "session" ? data(await sdk().auth.getUser()).user : session.user;
        if (!user?.email_confirmed_at || user.id !== binding.uid || mail(user.email) !== binding.email) throw forbidden();
        if (operation !== "session" && !validRevision(body.revision)) throw invalid();
        if (operation === "search") return await searchDirectory(body.query);
        if (operation === "poll") {
          const {revision} = await read("revision");
          if (revision === body.revision) return {ok:true,unchanged:true};
          if (revision < body.revision) throw error("conflict","Версия кабинета изменилась. Войдите снова.");
        }
        if (operation === "save") {
          const payload = snapshot(body.partner,body.workspace,binding.email,binding.id);
          row = await write(operation,body.revision,payload);
        }
      }
      row ||= await read("revision,payload");
      const id = binding.id || row.payload?.partner?.id;
      const result = snapshot(row.payload?.partner,row.payload?.workspace,binding.email,id);
      if (signin) window.sessionStorage.setItem(bindingKey,JSON.stringify({...binding,id}));
      return {ok:true,...result,revision:row.revision,expiresAt:binding.expiresAt};
    } catch (err) {
      if (signedIn || (body.finishSetup && pendingSetup)) await logout().catch(()=>{});
      return err?.ok === false && err.code && err.message ? err : unavailable();
    }
  }

  if (window.PalanartAuthConfig?.supabaseUrl !== url || !window.PalanartAuthConfig.supabaseAnonKey || typeof window.supabase?.createClient !== "function") return;
  window.PalanartPartnerSync = {enabled:true,request};
})();
