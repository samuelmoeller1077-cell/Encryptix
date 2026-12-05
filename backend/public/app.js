// Standalone Encryptix web KeyPanel. Talks only to this backend's public
// /v1/panel/* endpoints. It has no secrets and enforces nothing by itself:
// it asks the backend whether a key is valid and shows the answer.
"use strict";

const el = {
	form: document.getElementById("form"),
	game: document.getElementById("game"),
	key: document.getElementById("key"),
	submit: document.getElementById("submit"),
	testBadge: document.getElementById("testBadge"),
	dot: document.getElementById("dot"),
	statusText: document.getElementById("statusText"),
	message: document.getElementById("message"),
	versionText: document.getElementById("versionText"),
	supportText: document.getElementById("supportText"),
};

const MESSAGES = {
	INVALID_KEY_FORMAT: "That does not look like a valid key. Check it for typos.",
	INVALID_KEY: "This key is not valid. Check it for typos and try again.",
	KEY_EXPIRED: "This key has expired. Please use a new key.",
	KEY_REVOKED: "This key has been revoked and can no longer be used.",
	WRONG_UNIVERSE: "This key is not valid for the selected experience.",
	GAME_DISABLED: "This experience is currently disabled.",
	OUTDATED_VERSION: "The backend configuration is out of date. Please contact the operator.",
	DEV_KEY_IN_PRODUCTION: "This is a development key and does not work here.",
	ENVIRONMENT_MISMATCH: "This key belongs to a different environment.",
	RATE_LIMITED: "Too many attempts. Please wait a moment and try again.",
	SERVICE_UNAVAILABLE: "The license service is temporarily unavailable. Please try again.",
	INTERNAL_ERROR: "Something went wrong on the server. Please try again later.",
	NETWORK: "Cannot reach the backend. Is it running?",
	NO_GAME: "No experience is registered yet. Add one in Games.lua.",
};

const KEY_TYPE_NAMES = { "1h": "1-hour", "24h": "24-hour", "7d": "7-day", lifetime: "Lifetime" };

let busy = false;
let cooldownTimer = null;

function setStatus(kind, text) {
	el.dot.className = "dot" + (kind && kind !== "idle" ? " dot--" + kind : "");
	el.statusText.textContent = text;
	el.statusText.style.color = kind && kind !== "idle" ? "var(--text)" : "var(--subtext)";
}

function showMessage(kind, text) {
	if (!kind || !text) {
		el.message.hidden = true;
		return;
	}
	el.message.className = "message message--" + kind;
	el.message.textContent = text;
	el.message.hidden = false;
}

function setLoading(on) {
	busy = on;
	el.form.classList.toggle("is-loading", on);
	el.submit.disabled = on;
	el.key.disabled = on;
}

function messageFor(code) {
	return MESSAGES[code] || "Verification failed (" + code + ").";
}

function formatRemaining(seconds) {
	if (seconds <= 0) return "less than a minute";
	const d = Math.floor(seconds / 86400);
	const h = Math.floor((seconds % 86400) / 3600);
	const m = Math.floor((seconds % 3600) / 60);
	if (d > 0) return d + "d " + h + "h";
	if (h > 0) return h + "h " + m + "m";
	return Math.max(1, m) + "m";
}

async function api(path, options) {
	let res;
	try {
		res = await fetch(path, options);
	} catch (_e) {
		return { ok: false, code: "NETWORK" };
	}
	let body = null;
	try {
		body = await res.json();
	} catch (_e) {
		return { ok: false, code: res.ok ? "INTERNAL_ERROR" : "SERVICE_UNAVAILABLE" };
	}
	if (body && body.ok) return { ok: true, data: body.data };
	const err = (body && body.error) || {};
	return { ok: false, code: err.code || "INTERNAL_ERROR", retryAfter: err.retryAfterSeconds };
}

async function loadConfig() {
	setStatus("idle", "Loading...");
	el.submit.disabled = true;
	const r = await api("/v1/panel/config");
	if (!r.ok) {
		setStatus("error", "Backend not reachable");
		showMessage("error", messageFor(r.code));
		return;
	}
	const cfg = r.data;
	el.versionText.textContent = "v" + cfg.version + (cfg.environment === "development" ? "  development" : "");
	el.testBadge.hidden = cfg.environment !== "development";

	el.game.innerHTML = "";
	if (!cfg.games || cfg.games.length === 0) {
		const opt = document.createElement("option");
		opt.textContent = "No experience registered";
		opt.value = "";
		el.game.appendChild(opt);
		el.game.disabled = true;
		setStatus("warning", "No experience registered");
		showMessage("warning", messageFor("NO_GAME"));
		return;
	}
	for (const g of cfg.games) {
		const opt = document.createElement("option");
		opt.value = String(g.universeId);
		opt.textContent = g.name + "  (" + g.universeId + ")";
		el.game.appendChild(opt);
	}
	el.game.disabled = cfg.games.length === 1;
	el.submit.disabled = false;
	setStatus("idle", "Enter your license key");
	el.key.focus();
}

function startCooldown(seconds) {
	let left = Math.ceil(seconds);
	el.submit.disabled = true;
	el.key.disabled = true;
	clearInterval(cooldownTimer);
	const tick = () => {
		if (left <= 0) {
			clearInterval(cooldownTimer);
			el.submit.disabled = false;
			el.key.disabled = false;
			el.submit.querySelector(".button__label").textContent = "Verify key";
			return;
		}
		el.submit.querySelector(".button__label").textContent = "Try again in " + left + "s";
		left -= 1;
	};
	tick();
	cooldownTimer = setInterval(tick, 1000);
}

el.form.addEventListener("submit", async (e) => {
	e.preventDefault();
	if (busy) return;

	const universeId = Number(el.game.value);
	if (!universeId) {
		showMessage("warning", messageFor("NO_GAME"));
		return;
	}
	const key = el.key.value.trim().toUpperCase();
	if (key.length < 8) {
		setStatus("error", "Invalid format");
		showMessage("error", messageFor("INVALID_KEY_FORMAT"));
		return;
	}

	setLoading(true);
	setStatus("busy", "Verifying key...");
	showMessage(null);

	const r = await api("/v1/panel/verify", {
		method: "POST",
		headers: { "Content-Type": "application/json" },
		body: JSON.stringify({ key: key, universeId: universeId }),
	});
	setLoading(false);

	if (r.ok) {
		const d = r.data;
		const name = KEY_TYPE_NAMES[d.keyType] || d.keyType;
		const detail = d.lifetime || d.expiresInSeconds == null
			? "It never expires."
			: "Expires in " + formatRemaining(d.expiresInSeconds) + ".";
		setStatus("success", "Verified");
		showMessage("success", name + " license verified. " + detail);
		el.key.disabled = true;
		el.submit.disabled = true;
		return;
	}

	const warn = r.code === "RATE_LIMITED" || r.code === "SERVICE_UNAVAILABLE" || r.code === "NETWORK";
	setStatus(warn ? "warning" : "error", warn ? "Please try again" : "Verification failed");
	showMessage(warn ? "warning" : "error", messageFor(r.code));
	if (r.code === "RATE_LIMITED" && r.retryAfter) startCooldown(r.retryAfter);
});

loadConfig();
