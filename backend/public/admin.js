// Encryptix admin dashboard: generate, list and revoke license keys.
// The admin token is kept in sessionStorage (cleared when the tab closes) and
// sent as a Bearer header. All key logic runs on the backend.
"use strict";

const TOKEN_KEY = "encryptix_admin_token";
const $ = (id) => document.getElementById(id);

const KEY_TYPE_NAMES = { "1h": "1 hour", "24h": "24 hours", "7d": "7 days", lifetime: "Lifetime" };

let token = sessionStorage.getItem(TOKEN_KEY) || "";
let games = [];

function setLoading(btn, on) {
	btn.parentElement.classList.toggle("is-loading", on);
	btn.disabled = on;
}

function message(el, kind, text) {
	if (!kind) {
		el.hidden = true;
		return;
	}
	el.className = "message message--" + kind;
	el.textContent = text;
	el.hidden = false;
}

async function api(method, path, body) {
	let res;
	try {
		res = await fetch(path, {
			method,
			headers: {
				Authorization: "Bearer " + token,
				...(body ? { "Content-Type": "application/json" } : {}),
			},
			body: body ? JSON.stringify(body) : undefined,
		});
	} catch (_e) {
		return { ok: false, code: "NETWORK", message: "Cannot reach the backend." };
	}
	if (res.status === 401) {
		logout("Session expired. Sign in again.");
		return { ok: false, code: "UNAUTHORIZED" };
	}
	let json = null;
	try {
		json = await res.json();
	} catch (_e) {
		return { ok: false, code: "INVALID", message: "Unexpected response." };
	}
	if (json && json.ok) return { ok: true, data: json.data };
	const err = (json && json.error) || {};
	return { ok: false, code: err.code || "ERROR", message: err.message || "Request failed." };
}

// ---- auth ------------------------------------------------------------------

function showDashboard() {
	$("login").hidden = true;
	$("dashboard").hidden = false;
}

function logout(msg) {
	token = "";
	sessionStorage.removeItem(TOKEN_KEY);
	$("dashboard").hidden = true;
	$("login").hidden = false;
	if (msg) message($("loginMsg"), "warning", msg);
}

$("loginForm").addEventListener("submit", async (e) => {
	e.preventDefault();
	const value = $("token").value.trim();
	if (!value) return;
	token = value;
	setLoading($("loginBtn"), true);
	message($("loginMsg"), null);
	const r = await api("GET", "/v1/admin/context");
	setLoading($("loginBtn"), false);
	if (!r.ok) {
		token = "";
		if (r.code === "NOT_FOUND") message($("loginMsg"), "error", "Admin is disabled. Set ADMIN_TOKEN in backend/.env.");
		else if (r.code === "UNAUTHORIZED") message($("loginMsg"), "error", "Wrong admin token.");
		else message($("loginMsg"), "error", r.message || "Sign-in failed.");
		return;
	}
	sessionStorage.setItem(TOKEN_KEY, token);
	$("token").value = "";
	applyContext(r.data);
	showDashboard();
	loadKeys();
});

$("logout").addEventListener("click", () => logout());

// ---- context ---------------------------------------------------------------

function applyContext(ctx) {
	games = ctx.games || [];
	$("envBadge").hidden = ctx.environment !== "development";
	$("envMeta").textContent = "v" + ctx.version + "  |  " + ctx.environment;
	$("loginVersion").textContent = "Encryptix v" + ctx.version;

	$("genType").innerHTML = "";
	for (const t of ctx.keyTypes || ["1h", "24h", "7d", "lifetime"]) {
		const o = document.createElement("option");
		o.value = t;
		o.textContent = KEY_TYPE_NAMES[t] || t;
		$("genType").appendChild(o);
	}

	$("genGame").innerHTML = "";
	const usable = games.filter((g) => g.universeId !== 0);
	if (usable.length === 0) {
		const o = document.createElement("option");
		o.value = "";
		o.textContent = "No experience registered (edit Games.lua)";
		$("genGame").appendChild(o);
	} else {
		for (const g of usable) {
			const o = document.createElement("option");
			o.value = String(g.universeId);
			o.textContent = g.name + " (" + g.universeId + ")" + (g.enabled ? "" : " - disabled");
			$("genGame").appendChild(o);
		}
	}
}

// ---- generate --------------------------------------------------------------

$("genBtn").addEventListener("click", async () => {
	const universeId = Number($("genGame").value);
	if (!universeId) {
		message($("genMsg"), "warning", "Register an experience in Games.lua first.");
		return;
	}
	const count = Number($("genCount").value) || 1;
	const note = $("genNote").value.trim();
	setLoading($("genBtn"), true);
	message($("genMsg"), null);
	$("created").hidden = true;

	const r = await api("POST", "/v1/admin/keys", {
		type: $("genType").value,
		count: count,
		universeId: universeId,
		...(note ? { note: note } : {}),
	});
	setLoading($("genBtn"), false);

	if (!r.ok) {
		message($("genMsg"), "error", r.message || "Could not create keys.");
		return;
	}
	const list = $("createdList");
	list.innerHTML = "";
	for (const k of r.data.created) {
		const li = document.createElement("li");
		const span = document.createElement("span");
		span.textContent = k.key;
		const btn = document.createElement("button");
		btn.className = "copy";
		btn.type = "button";
		btn.textContent = "Copy";
		btn.addEventListener("click", () => copy(k.key, btn));
		li.appendChild(span);
		li.appendChild(btn);
		list.appendChild(li);
	}
	$("created").hidden = false;
	message($("genMsg"), "success", r.data.created.length + " key(s) created.");
	$("genNote").value = "";
	loadKeys();
});

$("copyAll").addEventListener("click", (e) => {
	const keys = Array.from($("createdList").querySelectorAll("li > span")).map((s) => s.textContent).join("\n");
	copy(keys, e.target);
});

async function copy(text, btn) {
	try {
		await navigator.clipboard.writeText(text);
		const old = btn.textContent;
		btn.textContent = "Copied";
		setTimeout(() => (btn.textContent = old), 1200);
	} catch (_e) {
		/* clipboard blocked; user can select manually */
	}
}

// ---- list + revoke ---------------------------------------------------------

function keyState(k) {
	if (k.status === "revoked") return ["revoked", "pill--revoked"];
	if (k.expiresAt && new Date(k.expiresAt).getTime() <= Date.now()) return ["expired", "pill--expired"];
	if (!k.activatedAt) return ["unused", "pill--unused"];
	return ["active", "pill--active"];
}

function gameName(universeId) {
	const g = games.find((x) => x.universeId === universeId);
	return g ? g.name : String(universeId);
}

async function loadKeys() {
	message($("listMsg"), null);
	const all = $("showRevoked").checked ? "?all=1" : "";
	const r = await api("GET", "/v1/admin/keys" + all);
	const body = $("keysBody");
	body.innerHTML = "";
	if (!r.ok) {
		message($("listMsg"), "error", r.message || "Could not load keys.");
		return;
	}
	if (r.data.keys.length === 0) {
		message($("listMsg"), "info", "No keys yet. Create one above.");
		return;
	}
	for (const k of r.data.keys) {
		const [label, cls] = keyState(k);
		const tr = document.createElement("tr");
		tr.appendChild(cell(k.keyPreview, "mono"));
		tr.appendChild(cell(k.keyType));
		tr.appendChild(cell(gameName(k.universeId)));
		tr.appendChild(pillCell(label, cls));
		tr.appendChild(cell(k.expiresAt ? new Date(k.expiresAt).toLocaleString() : "never", k.expiresAt ? "" : "muted"));
		tr.appendChild(cell(k.note || "", k.note ? "" : "muted"));
		const action = document.createElement("td");
		if (k.status === "active") {
			const btn = document.createElement("button");
			btn.className = "btn-revoke";
			btn.type = "button";
			btn.textContent = "Revoke";
			btn.addEventListener("click", () => revokeKey(k.id, btn));
			action.appendChild(btn);
		} else {
			action.textContent = "";
		}
		tr.appendChild(action);
		body.appendChild(tr);
	}
}

function cell(text, cls) {
	const td = document.createElement("td");
	td.textContent = text;
	if (cls) td.className = cls;
	return td;
}
function pillCell(label, cls) {
	const td = document.createElement("td");
	const span = document.createElement("span");
	span.className = "pill " + cls;
	span.textContent = label;
	td.appendChild(span);
	return td;
}

async function revokeKey(id, btn) {
	if (!confirm("Revoke this key? Active sessions end at their next re-check.")) return;
	btn.disabled = true;
	const reason = prompt("Reason (optional):") || undefined;
	const r = await api("POST", "/v1/admin/keys/" + encodeURIComponent(id) + "/revoke", reason ? { reason: reason } : undefined);
	if (!r.ok) {
		message($("listMsg"), "error", r.message || "Could not revoke.");
		btn.disabled = false;
		return;
	}
	loadKeys();
}

$("showRevoked").addEventListener("change", loadKeys);

// Auto sign-in if a token is already in this tab's session.
if (token) {
	api("GET", "/v1/admin/context").then((r) => {
		if (r.ok) {
			applyContext(r.data);
			showDashboard();
			loadKeys();
		} else {
			sessionStorage.removeItem(TOKEN_KEY);
			token = "";
		}
	});
}
