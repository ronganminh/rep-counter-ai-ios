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

  // Messages appear as a toast: errors stay (role=alert) until the next
  // message, other messages fade after a few seconds.
  let toastTimer = null;
  function status(text, isError = false) {
    const el = $("status");
    clearTimeout(toastTimer);
    el.textContent = text || "";
    el.hidden = !text;
    el.classList.toggle("error", Boolean(isError));
    el.classList.toggle("ok", Boolean(text) && !isError);
    el.setAttribute("role", isError ? "alert" : "status");
    if (text && !isError && !text.endsWith("…")) {
      toastTimer = setTimeout(() => {
        el.hidden = true;
      }, 5000);
    }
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

  // A table body with no rows gets one row of guidance instead.
  function emptyRow(tbody, title, hint) {
    const tr = document.createElement("tr");
    tr.className = "empty-row";
    const td = document.createElement("td");
    td.className = "empty";
    td.colSpan = tbody.closest("table").querySelectorAll("thead th").length || 2;
    td.appendChild(el("b", title));
    if (hint) td.appendChild(el("span", hint));
    tr.appendChild(td);
    tbody.appendChild(tr);
  }

  function badge(text, kind) {
    return el("span", text, "badge badge-" + kind);
  }

  function badges(list) {
    const wrap = el("span", null, "badges");
    for (const [text, kind] of list) wrap.appendChild(badge(text, kind));
    return wrap;
  }

  function smallButton(text) {
    const b = el("button", text, "btn btn-sm");
    b.type = "button";
    return b;
  }

  const TYPE_LABEL = { user: "người dùng", tester: "tester", reviewer: "reviewer" };

  const when = (iso) =>
    iso
      ? new Date(iso).toLocaleString("vi-VN", { dateStyle: "short", timeStyle: "short" })
      : "—";
  const mb = (n) => (Number(n) / (1024 * 1024)).toFixed(1) + " MB";
  const gb = (n) =>
    (Number(n) / (1024 * 1024 * 1024)).toLocaleString("vi-VN", { maximumFractionDigits: 1 });
  const num = (n) => Number(n || 0).toLocaleString("vi-VN");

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
    if (!session) throw new Error("Chưa đăng nhập");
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
    forbidden: "Tài khoản này không phải admin (admin_users).",
    mfa_required: "Cần xác thực hai lớp.",
    rate_limited: "Quá nhiều yêu cầu. Đợi một phút rồi thử lại.",
    confirm_mismatch: "Email bạn gõ không khớp.",
    not_a_tester: "Chỉ reset được tài khoản testerK@repcoach-ai.duckdns.org.",
    self_action: "Không thể làm việc này với chính tài khoản của bạn.",
    email_taken: "Đã có tài khoản dùng email này.",
    invalid_type: "Admin chỉ thêm được bằng SQL.",
    audit_failed: "Không ghi được audit log nên chưa làm gì cả.",
    video_unavailable: "Project này chưa cấu hình R2.",
    not_ready: "Video này chưa tải lên xong.",
  };

  // ------------------------------------------------------------ sign-in

  async function signInPassword(e) {
    e.preventDefault();
    const f = new FormData(e.target);
    status("Đang đăng nhập…");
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
      status("Trình duyệt chặn sessionStorage; hãy đăng nhập bằng email.", true);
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
      status("Phiên đăng nhập đã hết hạn, hãy thử lại.", true);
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
    status("Đã đăng xuất.");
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
    status("Đang xác minh…");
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

  function statCard(label, value, sub) {
    const c = el("div", null, "card stat");
    c.appendChild(el("span", label, "stat-label"));
    c.appendChild(el("span", value, "stat-value"));
    if (sub) c.appendChild(el("span", sub, "stat-sub"));
    return c;
  }

  async function loadOverview() {
    try {
      const o = await api("overview");
      const cards = $("overview-cards");
      clear(cards);
      const weeks = o.workouts_per_week || [];
      const thisWeek = weeks.length ? weeks[weeks.length - 1].workouts : 0;
      const kinds = Object.entries(o.ai_requests_month || {});
      const aiTotal = kinds.reduce((n, [, v]) => n + Number(v || 0), 0);
      cards.appendChild(statCard("Tổng người dùng", num(o.users)));
      cards.appendChild(
        statCard("Hoạt động 7 ngày (WAU)", num(o.wau), "Hôm nay (DAU): " + num(o.dau)),
      );
      cards.appendChild(statCard("Buổi tập tuần này", num(thisWeek), "North Star"));
      const ratio = o.beta_cap_bytes ? o.beta_bytes / o.beta_cap_bytes : 0;
      const beta = statCard(
        "Kho video beta",
        gb(o.beta_bytes) + " GB",
        "trên " + gb(o.beta_cap_bytes) + " GB · " + Math.round(ratio * 100) + "% đã dùng",
      );
      const bar = el("div", null, "bar");
      bar.setAttribute("role", "progressbar");
      bar.setAttribute("aria-label", "Kho video beta");
      bar.setAttribute("aria-valuemin", "0");
      bar.setAttribute("aria-valuemax", "100");
      bar.setAttribute("aria-valuenow", String(Math.round(ratio * 100)));
      const fill = el(
        "div",
        null,
        "bar-fill" + (ratio >= 0.86 ? " bad" : ratio >= 0.7 ? " warn" : ""),
      );
      fill.style.width = Math.min(ratio, 1) * 100 + "%"; // CSSOM, allowed by the CSP
      bar.appendChild(fill);
      beta.appendChild(bar);
      cards.appendChild(beta);
      cards.appendChild(statCard("AI requests tháng này", num(aiTotal)));

      const tb = $("overview-weeks");
      clear(tb);
      for (const w of weeks) tb.appendChild(row([w.week, w.workouts, w.users]));
      if (!weeks.length) {
        emptyRow(tb, "Chưa có buổi tập nào", "Số liệu xuất hiện khi người dùng đồng bộ buổi tập.");
      }
      const ai = $("overview-ai");
      clear(ai);
      for (const [k, n] of kinds) ai.appendChild(row([k, n]));
      if (!kinds.length) {
        emptyRow(ai, "Chưa có AI request nào trong tháng", "AI Coach chưa được dùng tháng này.");
      }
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
        const open = smallButton("Mở");
        open.addEventListener("click", () => openUser(u.id));
        const tags = [[TYPE_LABEL[u.account_type] || u.account_type, u.account_type]];
        if (u.admin) tags.push(["admin", "admin"]);
        if (u.banned) tags.push(["bị chặn", "banned"]);
        if (u.beta_sessions || u.beta_feedback) tags.push(["beta", "beta"]);
        const tr = row([
          u.email,
          badges(tags),
          u.provider,
          when(u.created_at),
          when(u.last_sign_in_at),
          u.workouts,
          u.reps,
          u.ai_credits,
          u.ai_used,
          (u.beta_upload ? "bật" : "tắt") + " · " + u.beta_sessions + " video · " +
          u.beta_feedback + " báo cáo",
          open,
        ]);
        for (const i of [5, 6, 7, 8]) tr.children[i].className = "num";
        tb.appendChild(tr);
      }
      if (!r.users.length) {
        emptyRow(
          tb,
          page.search || page.filter ? "Không tìm thấy người dùng nào" : "Chưa có người dùng",
          page.search || page.filter
            ? "Thử từ khoá khác hoặc chọn bộ lọc “Tất cả”."
            : "Tạo tài khoản ở tab “Tạo tài khoản”.",
        );
      }
      const end = Math.min(page.offset + PAGE_SIZE, page.total);
      $("users-page").textContent = page.total
        ? page.offset + 1 + "–" + end + " / " + page.total
        : "Không có kết quả";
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
      const title = $("detail-title");
      clear(title);
      title.appendChild(document.createTextNode(d.user.email || d.user.id));
      const tags = [[TYPE_LABEL[d.user.account_type] || d.user.account_type, d.user.account_type]];
      if (d.user.banned) tags.push(["bị chặn", "banned"]);
      if (d.user.beta_upload) tags.push(["gửi video beta: bật", "on"]);
      title.appendChild(document.createTextNode(" "));
      title.appendChild(badges(tags));
      $("detail-ai-content").hidden = true;
      $("detail-ai-content").textContent = "";
      const facts = $("detail-facts");
      clear(facts);
      for (
        const [k, v] of [
          ["User id", d.user.id],
          ["Loại", TYPE_LABEL[d.user.account_type] || d.user.account_type],
          ["Đăng nhập bằng", (d.user.providers || []).join(", ") || "email"],
          ["Ngày tạo", when(d.user.created_at)],
          ["Đăng nhập gần nhất", when(d.user.last_sign_in_at)],
          ["Bị chặn", d.user.banned ? "có" : "không"],
          ["Cho gửi video beta", d.user.beta_upload ? "có" : "không"],
          ["Credit AI", d.ai_credits],
          [
            "Đồng ý (consent)",
            "Chỉ lưu trên điện thoại (AI Coach v3, đồng ý video beta).",
          ],
        ]
      ) {
        const item = el("div");
        item.appendChild(el("dt", k));
        item.appendChild(el("dd", v));
        facts.appendChild(item);
      }
      const w = $("detail-workouts");
      clear(w);
      for (const x of d.workouts) {
        const tr = row([
          when(x.started_at),
          x.exercise_id,
          x.reps,
          x.duration_seconds,
          x.manual ? "có" : "",
        ]);
        tr.children[2].className = "num";
        tr.children[3].className = "num";
        w.appendChild(tr);
      }
      if (!d.workouts.length) {
        emptyRow(w, "Chưa có buổi tập đồng bộ", "Buổi tập hiện ở đây khi app đồng bộ lên server.");
      }
      const ai = $("detail-ai");
      clear(ai);
      for (const x of d.ai_requests) {
        let view = "";
        if (x.has_content) {
          view = smallButton("Xem câu trả lời");
          view.addEventListener("click", () => viewAi(x.request_id));
        }
        const tr = row([
          when(x.created_at),
          x.kind,
          x.amount,
          x.refunded ? "có" : "",
          view,
        ]);
        tr.children[2].className = "num";
        ai.appendChild(tr);
      }
      if (!d.ai_requests.length) {
        emptyRow(ai, "Chưa có AI request", "Người dùng này chưa dùng AI Coach.");
      }
      const fb = $("detail-feedback");
      clear(fb);
      for (const x of d.beta_feedback) {
        const tr = row([
          when(x.created_at),
          x.exercise_id,
          x.app_reps,
          x.user_reps,
          x.camera_angle,
          x.app_version,
        ]);
        tr.children[2].className = "num";
        tr.children[3].className = "num";
        fb.appendChild(tr);
      }
      if (!d.beta_feedback.length) {
        emptyRow(fb, "Chưa có báo cáo “Đếm sai?”", "Báo cáo xuất hiện khi tester bấm “Đếm sai?” ở màn kết quả.");
      }
      const vids = $("detail-videos");
      clear(vids);
      for (const x of d.beta_sessions) {
        let watch = "";
        if (x.status === "complete") {
          watch = smallButton("Mở video (link 15 phút)");
          watch.addEventListener("click", () => openVideo(x.id));
        }
        const tr = row([
          when(x.created_at),
          x.exercise_id,
          mb(x.bytes),
          x.status,
          watch,
        ]);
        tr.children[2].className = "num";
        vids.appendChild(tr);
      }
      if (!d.beta_sessions.length) {
        emptyRow(vids, "Chưa có video beta", "Video xuất hiện khi tester gửi một buổi tập từ app.");
      }
      const au = $("detail-audit");
      clear(au);
      for (const x of d.audit || []) {
        au.appendChild(row([when(x.created_at), x.action, x.admin_id]));
      }
      if (!(d.audit || []).length) {
        emptyRow(au, "Chưa có thao tác admin nào", "Mọi thao tác ghi và mỗi lần xem chat / video đều hiện ở đây.");
      }
      $("detail").scrollIntoView({ behavior: "smooth" });
    } catch (err) {
      status(err.message, true);
    }
  }

  async function viewAi(requestId) {
    if (!confirm("Việc xem câu trả lời AI này được ghi vào audit log. Tiếp tục?")) {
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
    if (!confirm("Việc mở video này được ghi vào audit log. Tiếp tục?")) {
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
      } else status("Hãy cho phép pop-up để mở video.", true);
    } catch (err) {
      if (tab) tab.close();
      status(err.message, true);
    }
  }

  const DONE = {
    ban: "Đã chặn tài khoản.",
    unban: "Đã mở chặn tài khoản.",
    send_password_reset: "Đã gửi email đặt lại mật khẩu.",
  };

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
            status("Đã xoá tài khoản.");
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
            "Reset tester này? Toàn bộ dữ liệu và video bị xoá, tài khoản được " +
              "tạo lại từ đầu với mật khẩu mới.",
          )
        ) return;
        const r = await api("reset_tester", { user_id: id });
        showSecrets([r]);
        $("detail").hidden = true;
        current = null;
        loadUsers();
        return;
      }
      if (action === "ban" && !confirm("Chặn tài khoản này? Người dùng bị đăng xuất và không đăng nhập được nữa.")) {
        return;
      }
      const params = { user_id: id };
      if (action === "credits_add" || action === "credits_set") {
        params.amount = Number($("credit-amount").value);
      }
      const r = await api(action, params);
      status(
        action.startsWith("credits")
          ? "Số dư credit: " + r.balance
          : (DONE[action] || "Đã xong."),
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
      const copy = el("button", "Sao chép", "btn btn-sm");
      copy.type = "button";
      const pw = a.password;
      copy.addEventListener("click", async () => {
        try {
          await navigator.clipboard.writeText(pw);
          copy.textContent = "Đã chép";
        } catch {
          copy.textContent = "Không chép được";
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
          ? "Đã gửi email mời tới " + r.email + "."
          : "Đã tạo tài khoản " + r.email + ".",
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
      status("Đã tạo " + r.accounts.length + " tester.");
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
    // Presentation only: mark the staging project in the top bar.
    $("env-badge").hidden = !String(cfg.supabase_url).includes("rvysencgtomkzwgdjaqh");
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
