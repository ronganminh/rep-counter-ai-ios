// RepCoach admin (L-D73). Plain JS, no libraries, no external scripts.
//
// Sign-in uses the Supabase Auth REST API with the project's publishable
// key (public by design; config.json is served by the backend from .env).
// Every data request goes to the admin-api Edge Function with the admin's
// own access token, which must be MFA (aal2); the function checks
// admin_users and does everything else with the service role. No service
// key is ever in the browser.
//
// Storage: the session (access + refresh token) and the OAuth PKCE verifier
// live in sessionStorage (this tab only). Generated passwords are only put
// in the "save these passwords" dialog and removed from the page when it
// closes; they are never stored.
//
// Data from the server is only ever written with textContent.
"use strict";

(() => {
  const $ = (id) => document.getElementById(id);
  const SESSION_KEY = "repcoach-admin-session";
  const VERIFIER_KEY = "repcoach-admin-pkce";
  const PAGE_SIZE = 50;
  let cfg = null;
  let session = null;
  let page = { offset: 0, total: 0, search: "", filter: "" };
  let current = null; // the user shown in the detail panel

  // ---------------------------------------------------------------- helpers

  function status(text, isError = false) {
    const el = $("status");
    el.textContent = text || "";
    el.classList.toggle("error", Boolean(isError));
  }

  function show(view) {
    for (const v of ["config", "login", "mfa", "app"]) {
      $("view-" + v).hidden = v !== view;
    }
    $("sign-out").hidden = !(view === "mfa" || view === "app");
  }

  function el(tag, text, cls) {
    const e = document.createElement(tag);
    if (text !== undefined && text !== null) e.textContent = String(text);
    if (cls) e.className = cls;
    return e;
  }

  function row(cells) {
    const tr = document.createElement("tr");
    for (const c of cells) {
      const td = document.createElement("td");
      if (c instanceof Node) td.appendChild(c);
      else td.textContent = c === null || c === undefined ? "" : String(c);
      tr.appendChild(td);
    }
    return tr;
  }

  function clear(node) {
    while (node.firstChild) node.removeChild(node.firstChild);
  }

  const when = (iso) => (iso ? new Date(iso).toLocaleString() : "—");
  const mb = (n) => (Number(n) / (1024 * 1024)).toFixed(1) + " MB";

  function b64url(bytes) {
    let s = "";
    for (const b of bytes) s += String.fromCharCode(b);
    return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
  }

  function claims(token) {
    try {
      const p = token.split(".")[1].replace(/-/g, "+").replace(/_/g, "/");
      return JSON.parse(atob(p + "=".repeat((4 - (p.length % 4)) % 4)));
    } catch {
      return {};
    }
  }

  function store(s) {
    session = s;
    try {
      if (s) sessionStorage.setItem(SESSION_KEY, JSON.stringify(s));
      else sessionStorage.removeItem(SESSION_KEY);
    } catch {
      // Private mode: the session lives in memory only.
    }
  }

  function load() {
    try {
      return JSON.parse(sessionStorage.getItem(SESSION_KEY) || "null");
    } catch {
      return null;
    }
  }

  function fromTokenResponse(t) {
    return {
      access_token: t.access_token,
      refresh_token: t.refresh_token,
      expires_at: Date.now() + (Number(t.expires_in) || 3600) * 1000,
    };
  }

  // ------------------------------------------------------------- Supabase

  async function authFetch(path, opts = {}) {
    const headers = {
      apikey: cfg.publishable_key,
      "content-type": "application/json",
    };
    if (opts.token) headers.authorization = "Bearer " + opts.token;
    const res = await fetch(cfg.supabase_url + "/auth/v1" + path, {
      method: opts.method || "POST",
      headers,
      body: opts.body ? JSON.stringify(opts.body) : undefined,
      credentials: "omit",
      referrerPolicy: "no-referrer",
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      const msg = data.msg || data.error_description || data.message ||
        data.error || "HTTP " + res.status;
      throw new Error(msg);
    }
    return data;
  }

  async function token() {
    if (!session) throw new Error("Not signed in");
    if (Date.now() > session.expires_at - 60_000) {
      const t = await authFetch("/token?grant_type=refresh_token", {
        body: { refresh_token: session.refresh_token },
      });
      store(fromTokenResponse(t));
    }
    return session.access_token;
  }

  async function api(action, params = {}) {
    const res = await fetch(cfg.supabase_url + "/functions/v1/admin-api", {
      method: "POST",
      headers: {
        authorization: "Bearer " + (await token()),
        apikey: cfg.publishable_key,
        "content-type": "application/json",
      },
      body: JSON.stringify({ action, ...params }),
      credentials: "omit",
      referrerPolicy: "no-referrer",
    });
    const data = await res.json().catch(() => ({}));
    if (!res.ok) {
      const name = data.error || "HTTP " + res.status;
      if (name === "mfa_required") await route();
      throw new Error(MESSAGES[name] || name);
    }
    return data;
  }

  const MESSAGES = {
    forbidden: "This account is not an admin (admin_users).",
    mfa_required: "Two-factor authentication is required.",
    rate_limited: "Too many requests. Wait a minute and try again.",
    confirm_mismatch: "The email you typed does not match.",
    not_a_tester: "Only testerK@repcoach-ai.duckdns.org accounts can be reset.",
    self_action: "You cannot do this to your own account.",
    email_taken: "An account with this email already exists.",
    invalid_type: "Admins can only be added with SQL.",
    audit_failed: "The audit log could not be written, so nothing was done.",
    video_unavailable: "R2 is not configured on this project.",
    not_ready: "This video has not finished uploading.",
  };

  // ------------------------------------------------------------ sign-in

  async function signInPassword(e) {
    e.preventDefault();
    const f = new FormData(e.target);
    status("Signing in…");
    try {
      const t = await authFetch("/token?grant_type=password", {
        body: { email: f.get("email"), password: f.get("password") },
      });
      e.target.reset();
      store(fromTokenResponse(t));
      await route();
    } catch (err) {
      status(err.message, true);
    }
  }

  async function signInProvider(provider) {
    const verifier = b64url(crypto.getRandomValues(new Uint8Array(32)));
    const challenge = b64url(
      new Uint8Array(
        await crypto.subtle.digest("SHA-256", new TextEncoder().encode(verifier)),
      ),
    );
    try {
      sessionStorage.setItem(VERIFIER_KEY, verifier);
    } catch {
      status("Session storage is blocked; use email sign-in.", true);
      return;
    }
    const u = new URL(cfg.supabase_url + "/auth/v1/authorize");
    u.searchParams.set("provider", provider);
    u.searchParams.set("redirect_to", location.origin + "/admin/");
    u.searchParams.set("code_challenge", challenge);
    u.searchParams.set("code_challenge_method", "s256");
    location.assign(u.toString());
  }

  async function finishOAuth() {
    const params = new URLSearchParams(location.search);
    const code = params.get("code");
    const error = params.get("error_description") || params.get("error");
    if (!code && !error) return;
    // Remove the code from the address bar and history right away.
    history.replaceState(null, "", location.pathname);
    if (error) {
      status(error, true);
      return;
    }
    let verifier = null;
    try {
      verifier = sessionStorage.getItem(VERIFIER_KEY);
      sessionStorage.removeItem(VERIFIER_KEY);
    } catch {
      // handled below
    }
    if (!verifier) {
      status("Sign-in expired, please try again.", true);
      return;
    }
    const t = await authFetch("/token?grant_type=pkce", {
      body: { auth_code: code, code_verifier: verifier },
    });
    store(fromTokenResponse(t));
  }

  async function signOut() {
    try {
      if (session) {
        await authFetch("/logout", { token: session.access_token });
      }
    } catch {
      // The local session is dropped anyway.
    }
    store(null);
    current = null;
    status("Signed out.");
    show("login");
  }

  // ------------------------------------------------------------------ MFA

  let factorId = null;

  async function startMfa() {
    const user = await authFetch("/user", {
      method: "GET",
      token: await token(),
    });
    $("who").textContent = user.email || "";
    const verified = (user.factors || []).find((f) =>
      f.factor_type === "totp" && f.status === "verified"
    );
    if (verified) {
      factorId = verified.id;
      $("mfa-enroll").hidden = true;
    } else {
      // Remove half-finished enrollments, then enroll a new factor.
      for (const f of user.factors || []) {
        if (f.factor_type === "totp" && f.status !== "verified") {
          await authFetch("/factors/" + encodeURIComponent(f.id), {
            method: "DELETE",
            token: await token(),
          }).catch(() => {});
        }
      }
      const enrolled = await authFetch("/factors", {
        token: await token(),
        body: {
          factor_type: "totp",
          friendly_name: "RepCoach admin " + new Date().toISOString().slice(0, 10),
        },
      });
      factorId = enrolled.id;
      const qr = enrolled.totp && enrolled.totp.qr_code;
      if (typeof qr === "string" && qr.startsWith("data:image/svg+xml")) {
        $("mfa-qr").src = qr;
      } else if (typeof qr === "string" && qr.trim().startsWith("<svg")) {
        $("mfa-qr").src = "data:image/svg+xml;utf8," + encodeURIComponent(qr);
      }
      $("mfa-secret").textContent = (enrolled.totp && enrolled.totp.secret) || "";
      $("mfa-enroll").hidden = false;
    }
    show("mfa");
  }

  async function verifyMfa(e) {
    e.preventDefault();
    const code = String(new FormData(e.target).get("code") || "").trim();
    status("Verifying…");
    try {
      const ch = await authFetch(
        "/factors/" + encodeURIComponent(factorId) + "/challenge",
        { token: await token() },
      );
      const t = await authFetch(
        "/factors/" + encodeURIComponent(factorId) + "/verify",
        { token: await token(), body: { challenge_id: ch.id, code } },
      );
      e.target.reset();
      $("mfa-secret").textContent = "";
      $("mfa-qr").removeAttribute("src");
      store(fromTokenResponse(t));
      await route();
    } catch (err) {
      status(err.message, true);
    }
  }

  // ------------------------------------------------------------- routing

  async function route() {
    if (!session) {
      show("login");
      return;
    }
    try {
      await token();
    } catch {
      store(null);
      show("login");
      return;
    }
    if (claims(session.access_token).aal !== "aal2") {
      await startMfa();
      return;
    }
    show("app");
    status("");
    $("who").textContent = claims(session.access_token).email || "";
    await loadOverview();
  }

  function selectTab(name) {
    for (const b of document.querySelectorAll("[data-tab]")) {
      b.setAttribute("aria-pressed", String(b.dataset.tab === name));
    }
    for (const t of ["overview", "users", "create"]) {
      $("tab-" + t).hidden = t !== name;
    }
    if (name === "overview") loadOverview();
    if (name === "users") loadUsers();
  }

  // ------------------------------------------------------------ overview

  async function loadOverview() {
    try {
      const o = await api("overview");
      const cards = $("overview-cards");
      clear(cards);
      const weeks = o.workouts_per_week || [];
      const thisWeek = weeks.length ? weeks[weeks.length - 1].workouts : 0;
      for (
        const [label, value] of [
          ["Users", o.users],
          ["Active today", o.dau],
          ["Active 7 days", o.wau],
          ["Workouts this week", thisWeek],
        ]
      ) {
        const c = el("div", null, "card");
        c.appendChild(el("b", value));
        c.appendChild(el("span", label, "muted"));
        cards.appendChild(c);
      }
      const tb = $("overview-weeks");
      clear(tb);
      for (const w of weeks) tb.appendChild(row([w.week, w.workouts, w.users]));
      const ratio = o.beta_cap_bytes ? o.beta_bytes / o.beta_cap_bytes : 0;
      $("overview-beta").value = Math.min(ratio, 1);
      $("overview-beta-text").textContent = mb(o.beta_bytes) + " of " +
        mb(o.beta_cap_bytes) + " (" + (ratio * 100).toFixed(1) + "%)";
      const ai = $("overview-ai");
      clear(ai);
      const kinds = Object.entries(o.ai_requests_month || {});
      if (!kinds.length) ai.appendChild(row(["No AI requests yet", ""]));
      for (const [k, n] of kinds) ai.appendChild(row([k, n]));
    } catch (err) {
      status(err.message, true);
    }
  }

  // --------------------------------------------------------------- users

  async function loadUsers() {
    try {
      const r = await api("list_users", {
        search: page.search,
        filter: page.filter,
        limit: PAGE_SIZE,
        offset: page.offset,
      });
      page.total = r.total;
      const tb = $("users-rows");
      clear(tb);
      for (const u of r.users) {
        const open = el("button", "Open");
        open.type = "button";
        open.addEventListener("click", () => openUser(u.id));
        const tags = [u.account_type];
        if (u.admin) tags.push("admin");
        if (u.banned) tags.push("banned");
        tb.appendChild(row([
          u.email,
          tags.join(", "),
          u.provider,
          when(u.created_at),
          when(u.last_sign_in_at),
          u.workouts,
          u.reps,
          u.ai_credits,
          u.ai_used,
          (u.beta_upload ? "on" : "off") + " · " + u.beta_sessions + " videos · " +
          u.beta_feedback + " reports",
          open,
        ]));
      }
      const end = Math.min(page.offset + PAGE_SIZE, page.total);
      $("users-page").textContent = page.total
        ? page.offset + 1 + "–" + end + " of " + page.total
        : "No users";
      $("users-prev").disabled = page.offset === 0;
      $("users-next").disabled = end >= page.total;
    } catch (err) {
      status(err.message, true);
    }
  }

  async function openUser(id) {
    try {
      const d = await api("user_detail", { user_id: id });
      current = d.user;
      $("detail").hidden = false;
      $("detail-title").textContent = d.user.email || d.user.id;
      $("detail-ai-content").hidden = true;
      $("detail-ai-content").textContent = "";
      const facts = $("detail-facts");
      clear(facts);
      for (
        const [k, v] of [
          ["User id", d.user.id],
          ["Type", d.user.account_type],
          ["Sign-in", (d.user.providers || []).join(", ") || "email"],
          ["Created", when(d.user.created_at)],
          ["Last sign-in", when(d.user.last_sign_in_at)],
          ["Banned", d.user.banned ? "yes" : "no"],
          ["Beta videos allowed", d.user.beta_upload ? "yes" : "no"],
          ["AI credits", d.ai_credits],
          [
            "Consent",
            "Stored on the phone only (AI Coach v3, beta video consent).",
          ],
        ]
      ) {
        facts.appendChild(el("dt", k));
        facts.appendChild(el("dd", v));
      }
      const w = $("detail-workouts");
      clear(w);
      for (const x of d.workouts) {
        w.appendChild(row([
          when(x.started_at),
          x.exercise_id,
          x.reps,
          x.duration_seconds,
          x.manual ? "yes" : "",
        ]));
      }
      const ai = $("detail-ai");
      clear(ai);
      for (const x of d.ai_requests) {
        let view = "";
        if (x.has_content) {
          view = el("button", "View answer");
          view.type = "button";
          view.addEventListener("click", () => viewAi(x.request_id));
        }
        ai.appendChild(row([
          when(x.created_at),
          x.kind,
          x.amount,
          x.refunded ? "yes" : "",
          view,
        ]));
      }
      const fb = $("detail-feedback");
      clear(fb);
      for (const x of d.beta_feedback) {
        fb.appendChild(row([
          when(x.created_at),
          x.exercise_id,
          x.app_reps,
          x.user_reps,
          x.camera_angle,
          x.app_version,
        ]));
      }
      const vids = $("detail-videos");
      clear(vids);
      for (const x of d.beta_sessions) {
        let watch = "";
        if (x.status === "complete") {
          watch = el("button", "Open video (15 min link)");
          watch.type = "button";
          watch.addEventListener("click", () => openVideo(x.id));
        }
        vids.appendChild(row([
          when(x.created_at),
          x.exercise_id,
          mb(x.bytes),
          x.status,
          watch,
        ]));
      }
      const au = $("detail-audit");
      clear(au);
      for (const x of d.audit || []) {
        au.appendChild(row([when(x.created_at), x.action, x.admin_id]));
      }
      $("detail").scrollIntoView({ behavior: "smooth" });
    } catch (err) {
      status(err.message, true);
    }
  }

  async function viewAi(requestId) {
    if (!confirm("Viewing this AI answer is recorded in the audit log. Continue?")) {
      return;
    }
    try {
      const r = await api("view_ai_content", {
        user_id: current.id,
        request_id: requestId,
      });
      const pre = $("detail-ai-content");
      pre.textContent = JSON.stringify(r.content, null, 2);
      pre.hidden = false;
    } catch (err) {
      status(err.message, true);
    }
  }

  async function openVideo(sessionId) {
    if (!confirm("Opening this video is recorded in the audit log. Continue?")) {
      return;
    }
    // Open the tab now (popup blockers), point it at the link when ready.
    const tab = window.open("about:blank", "_blank");
    try {
      const r = await api("video_url", {
        user_id: current.id,
        session_id: sessionId,
      });
      if (tab) {
        tab.opener = null;
        tab.location.replace(r.url);
      } else status("Allow pop-ups to open the video.", true);
    } catch (err) {
      if (tab) tab.close();
      status(err.message, true);
    }
  }

  async function act(action) {
    if (!current) return;
    const id = current.id;
    try {
      if (action === "delete_user") {
        const dlg = $("delete-dialog");
        const form = $("delete-form");
        form.reset();
        dlg.showModal();
        dlg.addEventListener("close", async function onClose() {
          dlg.removeEventListener("close", onClose);
          if (dlg.returnValue !== "delete") return;
          const typed = form.elements.confirm.value;
          form.reset();
          try {
            await api("delete_user", { user_id: id, confirm_email: typed });
            status("Account deleted.");
            $("detail").hidden = true;
            current = null;
            loadUsers();
          } catch (err) {
            status(err.message, true);
          }
        });
        return;
      }
      if (action === "reset_tester") {
        if (
          !confirm(
            "Reset this tester? All their data and videos are deleted and the " +
              "account is created again, empty, with a new password.",
          )
        ) return;
        const r = await api("reset_tester", { user_id: id });
        showSecrets([r]);
        $("detail").hidden = true;
        current = null;
        loadUsers();
        return;
      }
      if (action === "ban" && !confirm("Ban this account? They are signed out and cannot sign in.")) {
        return;
      }
      const params = { user_id: id };
      if (action === "credits_add" || action === "credits_set") {
        params.amount = Number($("credit-amount").value);
      }
      const r = await api(action, params);
      status(
        action.startsWith("credits") ? "Credits: " + r.balance : "Done: " + action.replace(/_/g, " "),
      );
      openUser(id);
    } catch (err) {
      status(err.message, true);
    }
  }

  // -------------------------------------------------------------- create

  function showSecrets(accounts) {
    const tb = $("secret-rows");
    clear(tb);
    for (const a of accounts) {
      if (!a.password) continue;
      const copy = el("button", "Copy");
      copy.type = "button";
      const pw = a.password;
      copy.addEventListener("click", async () => {
        try {
          await navigator.clipboard.writeText(pw);
          copy.textContent = "Copied";
        } catch {
          copy.textContent = "Copy failed";
        }
      });
      tb.appendChild(row([a.email, el("code", pw), copy]));
    }
    if (!tb.firstChild) return;
    const dlg = $("secret-dialog");
    dlg.addEventListener("close", function onClose() {
      dlg.removeEventListener("close", onClose);
      clear(tb); // the passwords leave the page with the dialog
    });
    dlg.showModal();
  }

  function creditsOf(form) {
    const v = String(new FormData(form).get("credits") || "").trim();
    return v === "" ? null : Number(v);
  }

  async function createOne(e) {
    e.preventDefault();
    const form = e.target;
    const f = new FormData(form);
    try {
      const r = await api("create_user", {
        email: String(f.get("email") || "").trim(),
        type: f.get("type"),
        credits: creditsOf(form),
        beta_upload: f.get("beta_upload") === "on",
        sample_history: f.get("sample_history") === "on",
        password_mode: f.get("password_mode"),
      });
      form.reset();
      if (r.password) showSecrets([r]);
      status(
        r.mode === "invite"
          ? "Invite sent to " + r.email + "."
          : "Account " + r.email + " created.",
      );
    } catch (err) {
      status(err.message, true);
    }
  }

  async function createBatch(e) {
    e.preventDefault();
    const form = e.target;
    const f = new FormData(form);
    try {
      const r = await api("create_testers", {
        count: Number(f.get("count")),
        credits: creditsOf(form),
        beta_upload: f.get("beta_upload") === "on",
      });
      showSecrets(r.accounts);
      status(r.accounts.length + " testers created.");
    } catch (err) {
      status(err.message, true);
    }
  }

  // ---------------------------------------------------------------- start

  async function start() {
    try {
      const res = await fetch("/admin/config.json", { cache: "no-store" });
      cfg = res.ok ? await res.json() : null;
    } catch {
      cfg = null;
    }
    if (!cfg || !cfg.supabase_url || !cfg.publishable_key) {
      show("config");
      return;
    }
    $("login-form").addEventListener("submit", signInPassword);
    for (const b of document.querySelectorAll("[data-provider]")) {
      b.addEventListener("click", () => signInProvider(b.dataset.provider));
    }
    $("mfa-form").addEventListener("submit", verifyMfa);
    $("sign-out").addEventListener("click", signOut);
    for (const b of document.querySelectorAll("[data-tab]")) {
      b.addEventListener("click", () => selectTab(b.dataset.tab));
    }
    for (const b of document.querySelectorAll("[data-act]")) {
      b.addEventListener("click", () => act(b.dataset.act));
    }
    $("overview-refresh").addEventListener("click", loadOverview);
    $("users-form").addEventListener("submit", (e) => {
      e.preventDefault();
      const f = new FormData(e.target);
      page = {
        offset: 0,
        total: 0,
        search: String(f.get("search") || ""),
        filter: String(f.get("filter") || ""),
      };
      loadUsers();
    });
    $("users-prev").addEventListener("click", () => {
      page.offset = Math.max(0, page.offset - PAGE_SIZE);
      loadUsers();
    });
    $("users-next").addEventListener("click", () => {
      page.offset += PAGE_SIZE;
      loadUsers();
    });
    $("create-form").addEventListener("submit", createOne);
    $("batch-form").addEventListener("submit", createBatch);

    session = load();
    try {
      await finishOAuth();
    } catch (err) {
      status(err.message, true);
    }
    await route();
  }

  start();
})();
