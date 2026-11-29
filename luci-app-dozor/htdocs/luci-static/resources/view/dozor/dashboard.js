'use strict';
'require view';
'require fs';
'require ui';
'require poll';

var TRANSPORT_META = [
	{ key: 'ping',    label: 'Ping',    color: '#3b82f6' },
	{ key: 'reality', label: 'Reality', color: '#10b981' },
	{ key: 'xhttp',   label: 'XHTTP',   color: '#8b5cf6' },
	{ key: 'vless',   label: 'VLESS',   color: '#06b6d4' },
	{ key: 'hy2',     label: 'HY2',     color: '#f59e0b' },
	{ key: 'trojan',  label: 'Trojan',  color: '#ec4899' },
	{ key: 'ss',      label: 'SS',      color: '#6366f1' },
	{ key: 'awg',     label: 'AWG',     color: '#14b8a6' },
	{ key: 'wg',      label: 'WG',      color: '#84cc16' }
];

var TYPE_BADGES = {
	reality: 'Reality',
	xhttp:   'XHTTP',
	vless:   'VLESS',
	hy2:     'HY2',
	trojan:  'Trojan',
	ss:      'SS',
	awg:     'AWG',
	wg:      'WG',
	host:    'HTTPS'
};

return view.extend({
	handleSaveApply: null,
	handleSave: null,
	handleReset: null,

	days: 7,
	activeTab: 'stats',
	chartServer: '',
	chartSeries: { ping: true, reality: true, xhttp: true, vless: true, hy2: true, trojan: true, ss: true, awg: true, wg: true },
	busy: false,
	pollRegistered: false,
	lastData: null,
	updateDismissed: false,
	updateInfo: null,
	previewItems: [],
	subItems: [],
	subNotes: [],
	subProfile: 'auto',
	subSearch: '',
	subGroupOverride: '',
	rawVisible: false,
	recentVisible: false,
	switchTabFn: null,

	load: function() {
		return Promise.all([
			fs.exec('/usr/bin/dozor', ['json-summary', String(this.days)]),
			fs.read('/etc/dozor/targets.conf').catch(function() { return ''; }),
			fs.read('/etc/dozor/settings.conf').catch(function() { return ''; }),
			fs.exec('/usr/bin/dozor', ['check-update']).catch(function() { return null; })
		]);
	},

	injectStyles: function() {
		if (document.getElementById('dozor-css'))
			return;

		var css = [
			'#dz-app {',
			'  --dz-bg: var(--background-color-high, Canvas);',
			'  --dz-surface: var(--background-color-medium, rgba(127,127,127,0.06));',
			'  --dz-surface-alt: var(--background-color-low, rgba(127,127,127,0.11));',
			'  --dz-text: var(--text-color-highest, inherit);',
			'  --dz-text-muted: var(--text-color-medium, rgba(127,127,127,0.85));',
			'  --dz-border: var(--border-color-medium, rgba(127,127,127,0.22));',
			'  --dz-border-strong: var(--border-color-high, rgba(127,127,127,0.38));',
			'  --dz-primary: var(--primary-color-high, #1976d2);',
			'  --dz-on-primary: var(--on-primary-color, hsl(0, 0%, 100%));',
			'  --dz-ok: var(--success-color-high, #10b981);',
			'  --dz-warn: var(--warn-color-high, #f59e0b);',
			'  --dz-bad: var(--error-color-high, #ef4444);',
			'  --dz-radius: 10px;',
			'  color: var(--dz-text);',
			'  max-width: 1380px;',
			'}',
			'.dz-title-row { display:flex; flex-wrap:wrap; align-items:center; justify-content:space-between; gap:10px; margin-bottom:14px; }',
			'.dz-title-row h2 { margin:0; display:flex; align-items:center; gap:10px; font-size:20px; font-weight:700; }',
			'.dz-ver-chip { font-size:11px; font-weight:600; padding:2px 8px; border-radius:999px; border:1px solid var(--dz-border); background:var(--dz-surface); color:var(--dz-text-muted); }',
			'.dz-update-banner { display:flex; flex-wrap:wrap; align-items:center; justify-content:space-between; gap:10px; padding:10px 14px; margin-bottom:14px; border-radius:var(--dz-radius); border:1px solid var(--dz-primary); background:var(--dz-surface); }',
			'.dz-card { background:var(--dz-bg); border:1px solid var(--dz-border); border-radius:var(--dz-radius); padding:14px 16px; margin-bottom:16px; box-shadow:0 1px 2px rgba(0,0,0,0.04); }',
			'.dz-card h3 { margin:0 0 12px 0; font-size:15px; font-weight:600; display:flex; align-items:center; justify-content:space-between; gap:8px; flex-wrap:wrap; }',
			'.dz-header-bar { display:flex; flex-wrap:wrap; align-items:center; justify-content:space-between; gap:12px; padding:12px 16px; }',
			'.dz-meta { display:flex; flex-wrap:wrap; align-items:center; gap:8px; font-size:13px; color:var(--dz-text-muted); }',
			'.dz-actions { display:flex; flex-wrap:wrap; align-items:center; gap:8px; }',
			'.dz-tabs { display:flex; flex-wrap:wrap; gap:6px; margin-bottom:16px; border-bottom:1px solid var(--dz-border); padding-bottom:10px; }',
			'.dz-tab-btn { padding:7px 14px; border:1px solid var(--dz-border); border-radius:8px; background:var(--dz-surface); color:var(--dz-text); cursor:pointer; font-weight:600; font-size:13px; transition:all .15s ease; }',
			'.dz-tab-btn:hover { border-color:var(--dz-primary); }',
			'.dz-tab-btn.active { background:var(--dz-primary); color:var(--dz-on-primary); border-color:var(--dz-primary); }',
			'.dz-kpis { display:grid; grid-template-columns:repeat(auto-fit, minmax(190px, 1fr)); gap:12px; margin-bottom:16px; }',
			'.dz-kpi { background:var(--dz-bg); border:1px solid var(--dz-border); border-radius:var(--dz-radius); padding:13px 15px; }',
			'.dz-kpi-label { font-size:12px; color:var(--dz-text-muted); margin-bottom:4px; }',
			'.dz-kpi-val { font-size:22px; font-weight:700; line-height:1.2; }',
			'.dz-kpi-sub { font-size:11px; color:var(--dz-text-muted); margin-top:4px; }',
			'.dz-pill { display:inline-flex; align-items:center; gap:5px; padding:2px 9px; border-radius:999px; font-size:12px; font-weight:600; line-height:1.45; border:1px solid transparent; white-space:nowrap; }',
			'.dz-ok { background:rgba(16,185,129,0.14); color:var(--dz-ok); border-color:rgba(16,185,129,0.28); }',
			'.dz-warn { background:rgba(245,158,11,0.14); color:var(--dz-warn); border-color:rgba(245,158,11,0.3); }',
			'.dz-bad { background:rgba(239,68,68,0.14); color:var(--dz-bad); border-color:rgba(239,68,68,0.3); }',
			'.dz-muted { background:var(--dz-surface-alt); color:var(--dz-text-muted); border-color:var(--dz-border); }',
			'.dz-info { background:rgba(25,118,210,0.12); color:var(--dz-primary); border-color:rgba(25,118,210,0.28); }',
			'.dz-dot { width:7px; height:7px; border-radius:50%; background:currentColor; display:inline-block; }',
			'.dz-dot.pulse { animation:dz-pulse 1.5s infinite; }',
			'@keyframes dz-pulse { 0%,100%{ opacity:1; transform:scale(1);} 50%{ opacity:0.4; transform:scale(0.82);} }',
			'.dz-scroll { overflow-x:auto; }',
			'.dz-table { width:100%; border-collapse:collapse; font-size:13px; }',
			'.dz-table th, .dz-table td { padding:8px 8px; border-bottom:1px solid var(--dz-border); text-align:left; white-space:nowrap; vertical-align:middle; }',
			'.dz-table th { font-weight:600; color:var(--dz-text-muted); background:var(--dz-surface); font-size:12px; }',
			'.dz-sub { display:block; font-size:11px; color:var(--dz-text-muted); font-weight:400; }',
			'.dz-heatbar { display:flex; align-items:center; gap:2px; min-width:86px; }',
			'.dz-hb-cell { width:3px; height:15px; border-radius:2px; background:var(--dz-surface-alt); transition:transform .1s; }',
			'.dz-svc-row { display:grid; grid-template-columns:150px 1fr auto; gap:8px; align-items:center; margin-bottom:8px; }',
			'@media (max-width:640px) { .dz-svc-row { grid-template-columns:1fr; } }',
			'.dz-hb-cell:hover { transform:scaleY(1.25); }',
			'.dz-hb-2 { background:var(--dz-ok); }',
			'.dz-hb-1 { background:var(--dz-warn); }',
			'.dz-hb-0 { background:var(--dz-bad); }',
			'.dz-chart-wrap { position:relative; width:100%; overflow:hidden; }',
			'.dz-chart-controls { display:flex; flex-wrap:wrap; align-items:center; justify-content:space-between; gap:10px; margin-bottom:10px; }',
			'.dz-legend { display:flex; flex-wrap:wrap; gap:6px; }',
			'.dz-legend-btn { display:inline-flex; align-items:center; gap:6px; padding:3px 9px; border-radius:999px; font-size:12px; font-weight:600; border:1px solid var(--dz-border); background:var(--dz-surface); color:var(--dz-text); cursor:pointer; }',
			'.dz-legend-btn.off { opacity:0.42; }',
			'.dz-tooltip { position:absolute; pointer-events:none; padding:8px 10px; border-radius:8px; border:1px solid var(--dz-border-strong); background:var(--dz-bg); color:var(--dz-text); font-size:12px; box-shadow:0 6px 18px rgba(0,0,0,0.16); z-index:20; display:none; min-width:150px; }',
			'.dz-progress { width:100%; height:4px; background:var(--dz-surface-alt); border-radius:999px; overflow:hidden; margin-top:8px; }',
			'.dz-progress-bar { height:100%; background:var(--dz-primary); transition:width .3s ease; }',
			'.dz-grid-2 { display:grid; grid-template-columns:repeat(auto-fit, minmax(340px, 1fr)); gap:16px; }',
			'.dz-srv-grid { display:grid; grid-template-columns:repeat(auto-fill, minmax(290px, 1fr)); gap:12px; }',
			'.dz-srv-card { border:1px solid var(--dz-border); border-radius:var(--dz-radius); padding:12px 14px; background:var(--dz-surface); display:flex; flex-direction:column; gap:10px; }',
			'.dz-srv-head { display:flex; align-items:flex-start; justify-content:space-between; gap:8px; }',
			'.dz-srv-name { font-weight:700; font-size:14px; }',
			'.dz-srv-host { font-size:12px; color:var(--dz-text-muted); font-family:monospace; }',
			'.dz-chips { display:flex; flex-wrap:wrap; gap:6px; }',
			'.dz-chip { display:inline-flex; align-items:center; gap:5px; padding:3px 8px; border-radius:6px; font-size:12px; font-weight:600; border:1px solid var(--dz-border); background:var(--dz-bg); }',
			'.dz-chip-del { border:none; background:none; color:var(--dz-text-muted); cursor:pointer; padding:0 2px; font-weight:700; line-height:1; }',
			'.dz-chip-del:hover { color:var(--dz-bad); }',
			'.dz-textarea { width:100%; box-sizing:border-box; font-family:ui-monospace,SFMono-Regular,Menlo,Consolas,monospace; font-size:12px; line-height:1.45; padding:10px; border:1px solid var(--dz-border-strong); border-radius:8px; background:var(--dz-surface); color:var(--dz-text); }',
			'.dz-input, .dz-select { padding:6px 10px; border-radius:6px; border:1px solid var(--dz-border-strong); background:var(--dz-bg); color:var(--dz-text); font-size:13px; }',
			'.dz-hint { padding:10px 14px; background:var(--dz-surface); border-left:4px solid var(--dz-primary); border-radius:6px; font-size:13px; color:var(--dz-text-muted); margin-bottom:12px; line-height:1.5; }',
			'.dz-form-grid { display:grid; grid-template-columns:repeat(auto-fit, minmax(260px, 1fr)); gap:14px; }',
			'.dz-field { display:flex; flex-direction:column; gap:5px; }',
			'.dz-field label { font-size:12px; font-weight:600; color:var(--dz-text-muted); }',
			'.dz-output { margin-top:10px; padding:10px 12px; border-radius:8px; font-family:ui-monospace,Menlo,Consolas,monospace; font-size:12px; white-space:pre-wrap; background:var(--dz-surface); border:1px solid var(--dz-border-strong); }',
			'.dz-btn-sm { padding:3px 9px !important; font-size:12px !important; line-height:1.4 !important; }'
		].join('\n');

		document.head.appendChild(E('style', { id: 'dozor-css' }, css));
	},

	pill: function(text, cls, pulse) {
		var children = [];
		if (pulse)
			children.push(E('span', { class: 'dz-dot pulse' }));
		children.push(text);
		return E('span', { class: 'dz-pill ' + cls }, children);
	},

	fmtLocalTime: function(iso) {
		if (!iso) return 'нет';
		var d = new Date(iso);
		if (isNaN(d.getTime())) return iso;
		return d.toLocaleString();
	},

	fmtShortTime: function(iso) {
		if (!iso) return '';
		var d = new Date(iso);
		if (isNaN(d.getTime())) return iso;
		return d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
	},

	fmtAxisTime: function(iso) {
		if (!iso) return '';
		var d = new Date(iso);
		if (isNaN(d.getTime())) return iso;
		if (this.days <= 1)
			return d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
		var dd = String(d.getDate()).padStart(2, '0') + '.' + String(d.getMonth() + 1).padStart(2, '0');
		if (this.days <= 3)
			return dd + ' ' + d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
		return dd;
	},

	pctPill: function(pct, avgMs) {
		if (pct === null || pct === undefined)
			return this.pill('—', 'dz-muted');
		var cls = pct >= 99 ? 'dz-ok' : (pct >= 95 ? 'dz-warn' : 'dz-bad');
		var children = [ String(pct) + '%' ];
		var el = E('div', { style: 'display:inline-flex;flex-direction:column;gap:2px;align-items:flex-start' }, [
			this.pill(children[0], cls),
			avgMs != null ? E('span', { class: 'dz-sub' }, String(avgMs) + ' ms') : ''
		]);
		return el;
	},

	probeCell: function(ok, ms) {
		if (ok === null || ok === undefined)
			return this.pill('—', 'dz-muted');
		if (ok === true)
			return this.pill('OK' + (ms != null ? ' ' + ms + 'ms' : ''), 'dz-ok');
		return this.pill('FAIL', 'dz-bad');
	},

	parseSummary: function(execRes) {
		if (!execRes || execRes.code !== 0 || !execRes.stdout)
			throw new Error((execRes && execRes.stderr) || 'Не удалось получить json-summary');
		return JSON.parse(execRes.stdout);
	},

	/* Client-side AmneziaVPN vpn:// decoder (base64url + 4-byte qCompress BE size + zlib deflate) */
	decodeAmneziaVpnUri: function(uri) {
		var payload = uri.trim().replace(/^vpn:\/\//i, '');
		payload = payload.replace(/-/g, '+').replace(/_/g, '/');
		while (payload.length % 4 !== 0)
			payload += '=';
		var bin = atob(payload);
		var bytes = new Uint8Array(bin.length);
		for (var i = 0; i < bin.length; i++)
			bytes[i] = bin.charCodeAt(i);
		if (bytes.length < 6 || typeof DecompressionStream === 'undefined')
			return Promise.reject(new Error('Браузер не поддерживает DecompressionStream для vpn://'));

		var deflated = bytes.slice(4);
		var ds = new DecompressionStream('deflate');
		var writer = ds.writable.getWriter();
		writer.write(deflated);
		writer.close();
		return new Response(ds.readable).text().then(function(jsonText) {
			var obj = JSON.parse(jsonText);
			var out = [];
			var srvName = obj.description || obj.hostName || 'Amnezia-VPS';
			var containers = Array.isArray(obj.containers) ? obj.containers : [];
			containers.forEach(function(c) {
				if (c.awg && c.awg.last_config) {
					var lc = typeof c.awg.last_config === 'string' ? JSON.parse(c.awg.last_config) : c.awg.last_config;
					if (lc && lc.config)
						out.push({ kind: 'ini', name: srvName, ini: lc.config });
				}
				if (c.wireguard && c.wireguard.last_config) {
					var wlc = typeof c.wireguard.last_config === 'string' ? JSON.parse(c.wireguard.last_config) : c.wireguard.last_config;
					if (wlc && wlc.config)
						out.push({ kind: 'ini', name: srvName, ini: wlc.config });
				}
				if (c.xray && c.xray.last_config) {
					var xlc = typeof c.xray.last_config === 'string' ? JSON.parse(c.xray.last_config) : c.xray.last_config;
					var ob = xlc && Array.isArray(xlc.outbounds) ? xlc.outbounds[0] : null;
					if (ob && ob.protocol === 'vless' && ob.settings && ob.settings.vnext && ob.settings.vnext[0]) {
						var vn = ob.settings.vnext[0];
						var usr = vn.users && vn.users[0] ? vn.users[0] : {};
						var ss = ob.streamSettings || {};
						var rs = ss.realitySettings || {};
						var params = [
							'encryption=none',
							'security=' + encodeURIComponent(ss.security || 'reality'),
							'type=' + encodeURIComponent(ss.network || 'tcp')
						];
						if (rs.serverName) params.push('sni=' + encodeURIComponent(rs.serverName));
						if (rs.publicKey) params.push('pbk=' + encodeURIComponent(rs.publicKey));
						if (rs.shortId) params.push('sid=' + encodeURIComponent(rs.shortId));
						if (rs.fingerprint) params.push('fp=' + encodeURIComponent(rs.fingerprint));
						if (usr.flow) params.push('flow=' + encodeURIComponent(usr.flow));
						out.push({
							kind: 'link',
							link: 'vless://' + usr.id + '@' + vn.address + ':' + vn.port + '?' + params.join('&') + '#' + encodeURIComponent(srvName)
						});
					}
				}
			});
			return out;
		});
	},

	convertIniToLink: function(iniText, fallbackName) {
		var lines = iniText.replace(/\r/g, '').split('\n');
		var ep = '';
		var isAwg = false;
		lines.forEach(function(l) {
			var m = l.match(/^\s*([A-Za-z0-9_]+)\s*=\s*(.+)$/);
			if (!m) return;
			var k = m[1].toLowerCase();
			if (k === 'endpoint') ep = m[2].trim();
			if (k === 'jc' || k === 'h1' || k === 's1') isAwg = true;
		});
		if (!ep) return null;
		var bytes = new TextEncoder().encode(iniText);
		var bin = '';
		for (var i = 0; i < bytes.length; i++)
			bin += String.fromCharCode(bytes[i]);
		var b64 = btoa(bin);
		var scheme = isAwg ? 'awgconf' : 'wgconf';
		var host = ep.split(':')[0];
		var label = (fallbackName || host || (isAwg ? 'AWG' : 'WG')).replace(/#/g, '');
		return scheme + '://' + b64 + '#' + encodeURIComponent(label);
	},

	parseMixedInput: function(rawText) {
		var self = this;
		var trimmed = (rawText || '').trim();
		if (!trimmed) return Promise.resolve([]);

		var promises = [];
		var linkLines = [];

		/* Split into INI blocks ([Interface]...) and URI lines */
		var blocks = trimmed.split(/(?=\[Interface\])/i);
		blocks.forEach(function(blk) {
			var b = blk.trim();
			if (!b) return;
			if (/^\[Interface\]/i.test(b) && /\[Peer\]/i.test(b)) {
				var iniMatch = b.match(/\[Interface\][\s\S]*?(?=\n(?:vless|hy2|hysteria2|trojan|ss|vpn|iface|https?):\/\/|$)/i);
				var iniPart = iniMatch ? iniMatch[0].trim() : b;
				var restPart = b.slice(iniPart.length).trim();
				var conv = self.convertIniToLink(iniPart, '');
				if (conv) linkLines.push(conv);
				if (restPart) b = restPart; else return;
			}
			b.split('\n').forEach(function(line) {
				var l = line.trim();
				if (!l || l.charAt(0) === '#') return;
				if (/^vpn:\/\//i.test(l)) {
					promises.push(self.decodeAmneziaVpnUri(l).then(function(items) {
						items.forEach(function(it) {
							if (it.kind === 'ini') {
								var c = self.convertIniToLink(it.ini, it.name);
								if (c) linkLines.push(c);
							} else if (it.kind === 'link') {
								linkLines.push(it.link);
							}
						});
					}).catch(function(e) {
						ui.addNotification(null, E('p', {}, 'Ошибка vpn://: ' + e.message), 'warning');
					}));
				} else {
					linkLines.push(l);
				}
			});
		});

		return Promise.all(promises).then(function() {
			return linkLines.map(function(l) { return self.parseClientLink(l); }).filter(Boolean);
		});
	},

	parseClientLink: function(line) {
		var l = line.trim();
		if (!l || l.charAt(0) === '#') return null;
		var fragIdx = l.indexOf('#');
		var core = fragIdx >= 0 ? l.slice(0, fragIdx) : l;
		var frag = fragIdx >= 0 ? l.slice(fragIdx + 1) : '';
		var remark = frag;
		try { remark = decodeURIComponent(frag.replace(/\+/g, ' ')); } catch (e) {}

		var m = core.match(/^([a-zA-Z0-9+.-]+):\/\/(.*)$/);
		if (!m) return { name: l, host: '', type: 'unknown', link: l, valid: false, error: 'Неизвестный формат ссылки' };
		var scheme = m[1].toLowerCase();
		var rest = m[2];
		var host = '', port = '', type = scheme, err = null;

		var extractHp = function(auth) {
			var a = auth.indexOf('@') >= 0 ? auth.split('@').pop() : auth;
			a = a.split('/')[0].split('?')[0];
			if (a.charAt(0) === '[') {
				var end = a.indexOf(']');
				return { h: a.slice(1, end), p: a.slice(end + 2) };
			}
			var parts = a.split(':');
			return { h: parts[0] || '', p: parts[1] || '' };
		};

		if (scheme === 'vless') {
			var qIdx = rest.indexOf('?');
			var auth = qIdx >= 0 ? rest.slice(0, qIdx) : rest;
			var query = qIdx >= 0 ? rest.slice(qIdx + 1) : '';
			var sp = new URLSearchParams(query);
			var hp = extractHp(auth);
			host = hp.h; port = hp.p || '443';
			var t = (sp.get('type') || 'tcp').toLowerCase();
			var sec = (sp.get('security') || '').toLowerCase();
			type = (t === 'xhttp' || t === 'splithttp') ? 'xhttp' : (sec === 'reality' ? 'reality' : 'vless');
			if (auth.indexOf('@') < 0) err = 'Нет UUID';
		} else if (scheme === 'hy2' || scheme === 'hysteria2') {
			type = 'hy2';
			var hp2 = extractHp(rest.split('?')[0]);
			host = hp2.h; port = hp2.p || '443';
		} else if (scheme === 'trojan') {
			type = 'trojan';
			var hp3 = extractHp(rest.split('?')[0]);
			host = hp3.h; port = hp3.p || '443';
		} else if (scheme === 'ss') {
			type = 'ss';
			var main = rest.split('?')[0];
			if (main.indexOf('@') >= 0) {
				var hp4 = extractHp(main);
				host = hp4.h; port = hp4.p;
			} else {
				try {
					var dec = atob(main.split('/')[0].replace(/-/g, '+').replace(/_/g, '/'));
					var hp5 = extractHp(dec);
					host = hp5.h; port = hp5.p;
				} catch (e2) { err = 'Невалидный Base64 SS'; }
			}
		} else if (scheme === 'iface') {
			host = rest.split('/')[0];
			type = host.indexOf('wg') === 0 ? 'wg' : 'awg';
			port = '0';
		} else if (scheme === 'awgconf' || scheme === 'wgconf') {
			type = scheme === 'awgconf' ? 'awg' : 'wg';
			try {
				var ini = new TextDecoder().decode(Uint8Array.from(atob(rest.replace(/-/g, '+').replace(/_/g, '/')), function(c) { return c.charCodeAt(0); }));
				var em = ini.match(/Endpoint\s*=\s*([^\r\n]+)/i);
				if (em) {
					var hp6 = extractHp(em[1].trim());
					host = hp6.h; port = hp6.p || '51820';
				}
			} catch (e3) { err = 'Ошибка чтения конфига'; }
		} else if (scheme === 'http' || scheme === 'https') {
			type = 'host';
			var hp7 = extractHp(rest);
			host = hp7.h; port = hp7.p || '443';
		} else {
			err = 'Протокол не поддерживается';
		}

		if (!host && !err) err = 'Не найден хост';
		var cleanName = (remark || host)
			.replace(/\[[^\]]*\]/g, '')
			.replace(/\([^)]*\)/g, '')
			.replace(/[\s\-|_:/]+(VLESS|Reality|XHTTP|SplitHTTP|HY2|Hysteria2|Trojan|SS|Shadowsocks|AWG|AmneziaWG|WG|WireGuard)\s*$/i, '')
			.replace(/\s+(VLESS|Reality|XHTTP|SplitHTTP|HY2|Hysteria2|Trojan|SS|Shadowsocks|AWG|AmneziaWG|WG|WireGuard)\s*$/i, '')
			.replace(/\|/g, '-')
			.trim();
		if (!cleanName) cleanName = host || 'VPS';

		return {
			name: cleanName,
			remark: remark,
			host: host,
			port: port,
			type: type,
			link: l,
			valid: !err,
			error: err
		};
	},

	appendTargetsToFile: function(items, replaceMode) {
		var self = this;
		var validItems = items.filter(function(it) { return it.valid !== false && it.link && it.host; });
		if (validItems.length === 0) {
			ui.addNotification(null, E('p', {}, 'Нет валидных ссылок для добавления.'), 'warning');
			return Promise.resolve();
		}

		/* Unify server names by host across new batch */
		var hostToName = {};
		validItems.forEach(function(it) {
			if (!hostToName[it.host]) hostToName[it.host] = it.name;
			else it.name = hostToName[it.host];
		});

		return fs.read('/etc/dozor/targets.conf').catch(function() { return ''; }).then(function(oldText) {
			var lines = replaceMode ? [
				'# DoZor targets configuration',
				'# Managed via LuCI or manual editing'
			] : oldText.replace(/\r\n/g, '\n').split('\n');

			var existingKeys = {};
			lines.forEach(function(l) {
				var s = l.trim();
				if (!s || s.charAt(0) === '#') return;
				var parts = s.split('|').map(function(p) { return p.trim(); });
				if (parts.length >= 4) {
					existingKeys[parts[0] + '|' + parts[2] + '|' + parts.slice(3).join('|')] = true;
				}
			});

			var added = 0;
			validItems.forEach(function(it) {
				var line = it.name + ' | ' + it.host + ' | ' + it.type + ' | ' + it.link;
				var key = it.name + '|' + it.type + '|' + it.link;
				if (!existingKeys[key]) {
					lines.push(line);
					existingKeys[key] = true;
					added++;
				}
			});

			var nextText = lines.join('\n').replace(/\n{3,}/g, '\n\n') + '\n';
			return fs.write('/etc/dozor/targets.conf', nextText).then(function() {
				var editor = document.getElementById('dz-targets-editor');
				if (editor) editor.value = nextText;
				ui.addNotification(null, E('p', {}, 'Добавлено записей: ' + added + ' (проверка конфигурации...).'), 'info');
				return self.refreshStats(true);
			});
		});
	},

	removeTargetItem: function(srvName, type, value) {
		var self = this;
		return fs.read('/etc/dozor/targets.conf').then(function(txt) {
			var lines = txt.replace(/\r\n/g, '\n').split('\n').filter(function(l) {
				var s = l.trim();
				if (!s || s.charAt(0) === '#') return true;
				if (s.indexOf('|') >= 0) {
					var p = s.split('|').map(function(x) { return x.trim(); });
					if (p[0] === srvName) {
						if (!type) return false;
						if (p[2].toLowerCase() === type.toLowerCase() && p.slice(3).join('|') === value)
							return false;
					}
					return true;
				}
				return !value || s !== value;
			});
			var out = lines.join('\n') + '\n';
			return fs.write('/etc/dozor/targets.conf', out).then(function() {
				var editor = document.getElementById('dz-targets-editor');
				if (editor) editor.value = out;
				return self.refreshStats(true);
			});
		});
	},

	getProxyServerNames: function() {
		var seen = {};
		var out = [];
		var targets = (this.lastData && this.lastData.targets) || [];
		targets.forEach(function(t) {
			if (t && t.name && t.type && t.type !== 'host' && !seen[t.name]) {
				seen[t.name] = true;
				out.push(t.name);
			}
		});
		if (out.length === 0) {
			var summary = (this.lastData && this.lastData.summary) || [];
			summary.forEach(function(s) {
				if (s && s.name && !seen[s.name]) {
					seen[s.name] = true;
					out.push(s.name);
				}
			});
		}
		return out;
	},

	runSpeedtestModal: function(serverName) {
		var self = this;
		var queue = serverName ? [serverName] : self.getProxyServerNames();
		var cancelled = false;
		var statusEl = E('p', { style: 'margin-bottom:8px' },
			queue.length > 0
				? 'Замер скорости 1 МБ: подготовка...'
				: 'Нет активных прокси-транспортов для теста скорости.');
		var barEl = E('div', { class: 'dz-progress-bar', style: 'width:0%' });
		var progWrap = E('div', { class: 'dz-progress', style: queue.length > 0 ? 'margin-bottom:12px' : 'display:none' }, [ barEl ]);
		var tableWrap = E('div', {});
		var modalBody = E('div', {}, [ statusEl, progWrap, tableWrap ]);

		ui.showModal('Тест скорости: ' + (serverName || 'все серверы'), [
			modalBody,
			E('div', { class: 'right', style: 'margin-top:12px' }, [
				E('button', {
					class: 'cbi-button',
					click: function() { cancelled = true; ui.hideModal(); }
				}, 'Закрыть')
			])
		]);

		if (queue.length === 0) return;

		var resultsMap = {};
		queue.forEach(function(srv) {
			resultsMap[srv] = [ { server: srv, type: '—', ok: null, err: 'Ожидание...', ms: null, bytes: null } ];
		});

		var renderTable = function() {
			var rows = [];
			queue.forEach(function(srv) {
				(resultsMap[srv] || []).forEach(function(r) {
					var badge = r.ok === true
						? E('span', { class: 'dz-pill dz-ok' }, (r.mbps != null ? r.mbps + ' Мбит/с' : 'OK'))
						: (r.ok === false
							? E('span', { class: 'dz-pill dz-bad' }, r.err || 'FAIL')
							: E('span', { class: 'dz-pill dz-muted' }, r.err || 'Ожидание...'));
					rows.push(E('tr', {}, [
						E('td', {}, r.server),
						E('td', {}, TYPE_BADGES[r.type] || r.type),
						E('td', {}, badge),
						E('td', {}, r.ms != null ? String(r.ms) + ' ms' : '—'),
						E('td', {}, r.bytes != null ? String(Math.round(r.bytes / 1024)) + ' КБ' : '—')
					]));
				});
			});
			tableWrap.innerHTML = '';
			tableWrap.appendChild(E('div', { class: 'dz-scroll' }, [
				E('table', { class: 'dz-table' }, [
					E('thead', {}, E('tr', {}, [
						E('th', {}, 'Сервер'),
						E('th', {}, 'Транспорт'),
						E('th', {}, 'Скорость'),
						E('th', {}, 'Время'),
						E('th', {}, 'Объём')
					])),
					E('tbody', {}, rows)
				])
			]));
		};

		renderTable();
		var chain = Promise.resolve();
		var totalRows = 0;

		queue.forEach(function(srv, idx) {
			chain = chain.then(function() {
				if (cancelled) return;
				statusEl.textContent = 'Проверяю ' + (idx + 1) + ' из ' + queue.length + ': ' + srv + '...';
				resultsMap[srv] = [ { server: srv, type: '—', ok: null, err: 'Замер 1 МБ...', ms: null, bytes: null } ];
				renderTable();
				return fs.exec('/usr/bin/dozor', ['speedtest', srv]).then(function(res) {
					if (cancelled) return;
					if (!res || res.code !== 0 || !res.stdout)
						throw new Error((res && res.stderr) || 'Ошибка speedtest');
					var data = JSON.parse(res.stdout);
					if (data.results && data.results.length > 0) {
						resultsMap[srv] = data.results;
						totalRows += data.results.length;
					} else {
						resultsMap[srv] = [ { server: srv, type: '—', ok: false, err: 'Нет транспортов', ms: null, bytes: null } ];
					}
				}).catch(function(err) {
					if (cancelled) return;
					resultsMap[srv] = [ { server: srv, type: '—', ok: false, err: (err && err.message) || 'Таймаут RPC', ms: null, bytes: null } ];
				}).then(function() {
					if (cancelled) return;
					barEl.style.width = Math.round(((idx + 1) / queue.length) * 100) + '%';
					renderTable();
				});
			});
		});

		chain.then(function() {
			if (cancelled) return;
			progWrap.style.display = 'none';
			statusEl.textContent = 'Тест скорости завершён (транспортов: ' + totalRows + ').';
		});
	},

	serviceCell: function(probe) {
		if (!probe)
			return this.pill('—', 'dz-muted');
		if (probe.ok) {
			var sec = probe.ms != null ? (probe.ms / 1000).toFixed(2) + ' с' : 'OK';
			return this.pill(sec, 'dz-ok');
		}
		var errTxt = probe.ms != null && probe.ms >= 3800 ? 'Таймаут' : 'Сбой';
		return this.pill(errTxt, 'dz-bad');
	},

	buildServiceMatrixTable: function(results) {
		var self = this;
		var refRow = (results || []).find(function(r) { return Array.isArray(r.items) && r.items.length > 0; });
		var firstItems = refRow ? refRow.items : [];
		var rows = (results || []).map(function(r) {
			var vCls = r.level === 'ok' ? 'dz-ok' : (r.level === 'warn' ? 'dz-warn' : (r.level === 'muted' ? 'dz-muted' : 'dz-bad'));
			var items = Array.isArray(r.items) ? r.items : [];
			var cells = [
				E('td', {}, [ E('strong', {}, r.server), E('span', { class: 'dz-sub' }, TYPE_BADGES[r.transport] || r.transport || '—') ])
			];
			if (items.length > 0) {
				items.forEach(function(it) {
					cells.push(E('td', {}, self.serviceCell(it)));
				});
			} else {
				for (var i = 0; i < firstItems.length; i++)
					cells.push(E('td', {}, self.pill('—', 'dz-muted')));
			}
			cells.push(E('td', {}, self.pill(r.verdict, vCls)));
			return E('tr', {}, cells);
		});
		var heads = [ E('th', {}, 'Сервер') ];
		firstItems.forEach(function(it) {
			heads.push(E('th', { title: it.url || '' }, it.label));
		});
		heads.push(E('th', {}, 'Статус'));
		return E('div', { class: 'dz-scroll' }, [
			E('table', { class: 'dz-table' }, [
				E('thead', {}, E('tr', {}, heads)),
				E('tbody', {}, rows)
			])
		]);
	},

	runServicesModal: function(serverName) {
		var self = this;
		var queue = serverName ? [serverName] : self.getProxyServerNames();
		var cancelled = false;
		var statusEl = E('p', { style: 'margin-bottom:8px' },
			queue.length > 0
				? 'Проверяю настроенные сервисы через прокси-транспорты...'
				: 'Нет настроенных прокси-транспортов для проверки сервисов.');
		var barEl = E('div', { class: 'dz-progress-bar', style: 'width:0%' });
		var progWrap = E('div', { class: 'dz-progress', style: queue.length > 0 ? 'margin-bottom:12px' : 'display:none' }, [ barEl ]);
		var tableWrap = E('div', {});
		var modalBody = E('div', {}, [ statusEl, progWrap, tableWrap ]);

		ui.showModal('Проверка сервисов: ' + (serverName || 'все серверы'), [
			modalBody,
			E('div', { class: 'right', style: 'margin-top:12px' }, [
				E('button', {
					class: 'cbi-button',
					click: function() { cancelled = true; ui.hideModal(); }
				}, 'Закрыть')
			])
		]);

		if (queue.length === 0) return;

		var rowsList = queue.map(function(srv) {
			return { server: srv, transport: '—', items: [], verdict: 'Ожидание', level: 'muted' };
		});

		var renderTable = function() {
			tableWrap.innerHTML = '';
			tableWrap.appendChild(self.buildServiceMatrixTable(rowsList));
		};

		renderTable();
		var chain = Promise.resolve();
		var checkedCount = 0;

		queue.forEach(function(srv, idx) {
			chain = chain.then(function() {
				if (cancelled) return;
				statusEl.textContent = 'Проверяю ' + (idx + 1) + ' из ' + queue.length + ': ' + srv + '...';
				rowsList[idx].verdict = 'Проверка...';
				renderTable();
				return fs.exec('/usr/bin/dozor', ['check-services', srv]).then(function(res) {
					if (cancelled) return;
					if (!res || res.code !== 0 || !res.stdout)
						throw new Error((res && res.stderr) || 'Ошибка check-services');
					var svc = JSON.parse(res.stdout);
					if (svc.results && svc.results.length > 0) {
						rowsList[idx] = svc.results[0];
						checkedCount++;
					} else {
						rowsList[idx] = { server: srv, transport: '—', items: [], verdict: 'Нет данных', level: 'muted' };
					}
				}).catch(function(err) {
					if (cancelled) return;
					rowsList[idx] = { server: srv, transport: '—', items: [], verdict: (err && err.message && err.message.indexOf('timed out') !== -1) ? 'Таймаут RPC' : 'Ошибка RPC', level: 'bad' };
				}).then(function() {
					if (cancelled) return;
					barEl.style.width = Math.round(((idx + 1) / queue.length) * 100) + '%';
					renderTable();
				});
			});
		});

		chain.then(function() {
			if (cancelled) return;
			progWrap.style.display = 'none';
			statusEl.textContent = 'Проверено серверов: ' + checkedCount + ' из ' + queue.length + '.';
			self.refreshStats(true);
		});
	},

	buildLatencyChart: function(data) {
		var self = this;
		var summary = data.summary || [];
		var tsAll = data.timeseries || [];
		if (summary.length === 0 || tsAll.length === 0) {
			return E('div', { class: 'dz-card' }, [
				E('h3', {}, 'График задержки и сбоев'),
				E('p', { style: 'color:var(--dz-text-muted);margin:0' }, 'График появится после первого замера.')
			]);
		}

		if (!self.chartServer || !summary.some(function(s) { return s.name === self.chartServer; }))
			self.chartServer = summary[0].name;

		var points = tsAll.filter(function(r) { return r.name === self.chartServer; });

		/* Discover which metrics actually exist in this server's points */
		var activeMetrics = TRANSPORT_META.filter(function(m) {
			return points.some(function(p) { return p[m.key + '_ok'] !== null && p[m.key + '_ok'] !== undefined; });
		});

		var srvSelect = E('select', {
			class: 'dz-select',
			change: function(ev) {
				self.chartServer = ev.target.value;
				self.renderStatsInto(self.lastData);
			}
		}, summary.map(function(s) {
			return E('option', { value: s.name, selected: s.name === self.chartServer ? 'selected' : null }, s.name);
		}));

		var legend = E('div', { class: 'dz-legend' }, activeMetrics.map(function(m) {
			var on = self.chartSeries[m.key] !== false;
			return E('button', {
				type: 'button',
				class: 'dz-legend-btn' + (on ? '' : ' off'),
				click: function() {
					self.chartSeries[m.key] = !on;
					self.renderStatsInto(self.lastData);
				}
			}, [
				E('span', { style: 'width:9px;height:9px;border-radius:50%;background:' + m.color }),
				m.label
			]);
		}));

		var W = 900, H = 220, PAD_L = 46, PAD_R = 16, PAD_T = 16, PAD_B = 28;
		var plotW = W - PAD_L - PAD_R;
		var plotH = H - PAD_T - PAD_B;

		var maxMs = 100;
		points.forEach(function(p) {
			activeMetrics.forEach(function(m) {
				if (self.chartSeries[m.key] === false) return;
				var v = p[m.key + '_ms'];
				if (typeof v === 'number' && v > maxMs) maxMs = v;
			});
		});
		maxMs = Math.ceil((maxMs * 1.15) / 50) * 50;

		var ns = 'http://www.w3.org/2000/svg';
		var svgEl = function(tag, attrs, text) {
			var el = document.createElementNS(ns, tag);
			if (attrs) {
				Object.keys(attrs).forEach(function(k) {
					if (attrs[k] !== null && attrs[k] !== undefined)
						el.setAttribute(k, String(attrs[k]));
				});
			}
			if (text !== undefined) el.textContent = text;
			return el;
		};

		var svg = svgEl('svg', { viewBox: '0 0 ' + W + ' ' + H, style: 'width:100%;height:auto;display:block;user-select:none' });

		/* Horizontal gridlines */
		for (var g = 0; g <= 4; g++) {
			var yVal = Math.round((maxMs / 4) * (4 - g));
			var gy = PAD_T + (plotH / 4) * g;
			svg.appendChild(svgEl('line', {
				x1: PAD_L, y1: gy, x2: W - PAD_R, y2: gy,
				stroke: 'currentColor', 'stroke-opacity': '0.12', 'stroke-dasharray': g === 4 ? '' : '3,3'
			}));
			svg.appendChild(svgEl('text', {
				x: PAD_L - 6, y: gy + 4, 'text-anchor': 'end',
				fill: 'currentColor', 'fill-opacity': '0.6', 'font-size': '10'
			}, String(yVal) + 'ms'));
		}

		var xAt = function(idx) {
			if (points.length <= 1) return PAD_L + plotW / 2;
			return PAD_L + (idx / (points.length - 1)) * plotW;
		};
		var yAt = function(ms) {
			var clamped = Math.max(0, Math.min(maxMs, ms));
			return PAD_T + plotH - (clamped / maxMs) * plotH;
		};

		/* X labels */
		var stepLbl = Math.max(1, Math.floor(points.length / 6));
		for (var xi = 0; xi < points.length; xi += stepLbl) {
			svg.appendChild(svgEl('text', {
				x: xAt(xi), y: H - 6, 'text-anchor': 'middle',
				fill: 'currentColor', 'fill-opacity': '0.55', 'font-size': '10'
			}, self.fmtAxisTime(points[xi].ts)));
		}

		/* Series lines & failure dots */
		activeMetrics.forEach(function(m) {
			if (self.chartSeries[m.key] === false) return;
			var segments = [];
			var cur = [];
			points.forEach(function(p, idx) {
				var ok = p[m.key + '_ok'];
				var ms = p[m.key + '_ms'];
				if (ok === true && typeof ms === 'number') {
					cur.push(xAt(idx).toFixed(1) + ',' + yAt(ms).toFixed(1));
				} else {
					if (cur.length > 0) { segments.push(cur); cur = []; }
					if (ok === false) {
						svg.appendChild(svgEl('circle', {
							cx: xAt(idx).toFixed(1), cy: (PAD_T + plotH - 4).toFixed(1),
							r: '3.8', fill: '#ef4444', stroke: 'var(--dz-bg)', 'stroke-width': '1'
						}));
					}
				}
			});
			if (cur.length > 0) segments.push(cur);

			segments.forEach(function(seg) {
				if (seg.length === 1) {
					var xy = seg[0].split(',');
					svg.appendChild(svgEl('circle', { cx: xy[0], cy: xy[1], r: '2.5', fill: m.color }));
				} else {
					svg.appendChild(svgEl('polyline', {
						fill: 'none', stroke: m.color, 'stroke-width': '2',
						'stroke-linejoin': 'round', 'stroke-linecap': 'round',
						points: seg.join(' ')
					}));
				}
			});
		});

		/* Hover crosshair + tooltip */
		var guide = svgEl('line', {
			x1: PAD_L, y1: PAD_T, x2: PAD_L, y2: PAD_T + plotH,
			stroke: 'currentColor', 'stroke-opacity': '0.35', 'stroke-dasharray': '3,3',
			style: 'display:none'
		});
		svg.appendChild(guide);

		var tooltip = E('div', { class: 'dz-tooltip' });
		var wrap = E('div', { class: 'dz-chart-wrap' }, [svg, tooltip]);

		var showAt = function(clientX) {
			var rect = svg.getBoundingClientRect();
			if (!rect.width || points.length === 0) return;
			var relX = ((clientX - rect.left) / rect.width) * W;
			var idx = Math.round(((relX - PAD_L) / plotW) * Math.max(1, points.length - 1));
			idx = Math.max(0, Math.min(points.length - 1, idx));
			var pt = points[idx];
			var gx = xAt(idx);
			guide.setAttribute('x1', gx);
			guide.setAttribute('x2', gx);
			guide.style.display = '';

			var rows = [ E('div', { style: 'font-weight:700;margin-bottom:4px' }, self.fmtLocalTime(pt.ts)) ];
			activeMetrics.forEach(function(m) {
				if (self.chartSeries[m.key] === false) return;
				var ok = pt[m.key + '_ok'];
				var ms = pt[m.key + '_ms'];
				if (ok === null || ok === undefined) return;
				rows.push(E('div', { style: 'display:flex;justify-content:space-between;gap:12px' }, [
					E('span', {}, [
						E('span', { style: 'display:inline-block;width:7px;height:7px;border-radius:50%;margin-right:5px;background:' + m.color }),
						m.label
					]),
					E('strong', { style: 'color:' + (ok ? 'var(--dz-ok)' : 'var(--dz-bad)') },
						ok ? (ms + ' ms') : 'FAIL')
				]));
			});
			tooltip.innerHTML = '';
			rows.forEach(function(r) { tooltip.appendChild(r); });
			tooltip.style.display = 'block';
			var pctX = (gx / W) * 100;
			tooltip.style.left = pctX > 65 ? 'auto' : (pctX + 2) + '%';
			tooltip.style.right = pctX > 65 ? (102 - pctX) + '%' : 'auto';
			tooltip.style.top = '8px';
		};

		svg.addEventListener('mousemove', function(e) { showAt(e.clientX); });
		svg.addEventListener('mouseleave', function() { guide.style.display = 'none'; tooltip.style.display = 'none'; });

		return E('div', { class: 'dz-card' }, [
			E('h3', {}, [
				E('span', {}, 'График отклика (' + self.days + ' дн.)'),
				srvSelect
			]),
			E('div', { class: 'dz-chart-controls' }, [
				legend,
				E('span', { style: 'font-size:11px;color:var(--dz-text-muted)' }, '● красные точки — сбой или блок 16 КБ')
			]),
			wrap
		]);
	},

	buildHeaderAndStats: function(data) {
		var self = this;
		var st = data.status || {};
		var eng = data.engine || {};
		var summary = data.summary || [];
		var failures = data.failures || [];
		var recent = data.recent || [];

		var stableCnt = summary.filter(function(s) { return s.level === 'ok'; }).length;
		var allUptimes = [];
		summary.forEach(function(s) {
			['reality_pct', 'xhttp_pct', 'vless_pct', 'hy2_pct', 'trojan_pct', 'ss_pct', 'awg_pct', 'wg_pct'].forEach(function(k) {
				if (typeof s[k] === 'number') allUptimes.push(s[k]);
			});
		});
		var avgUptime = allUptimes.length
			? (allUptimes.reduce(function(a, b) { return a + b; }, 0) / allUptimes.length).toFixed(1) + '%'
			: '—';

		var totalStalls = summary.reduce(function(acc, s) { return acc + (s.stalls_16k || 0); }, 0);

		var runBtn = function(cmd, args, msg) {
			self.busy = true;
			fs.exec(cmd, args).then(function() {
				ui.addNotification(null, E('p', {}, msg), 'info');
				self.busy = false;
				return self.refreshStats(true);
			}).catch(function(err) {
				self.busy = false;
				ui.addNotification(null, E('p', {}, 'Ошибка: ' + err.message), 'error');
			});
		};

		var daySelect = E('select', {
			class: 'dz-select',
			change: function(ev) {
				self.days = parseInt(ev.target.value, 10) || 7;
				self.refreshStats(true);
			}
		}, [
			E('option', { value: '1', selected: self.days === 1 ? 'selected' : null }, 'За 24 часа'),
			E('option', { value: '3', selected: self.days === 3 ? 'selected' : null }, 'За 3 дня'),
			E('option', { value: '7', selected: self.days === 7 ? 'selected' : null }, 'За 7 дней'),
			E('option', { value: '14', selected: self.days === 14 ? 'selected' : null }, 'За 14 дней'),
			E('option', { value: '30', selected: self.days === 30 ? 'selected' : null }, 'За 30 дней')
		]);

		var probeProgress = '';
		if (st.probe_running) {
			var ps = st.probe_state || {};
			var pct = (ps.total && ps.index) ? Math.min(100, Math.round((ps.index / ps.total) * 100)) : 35;
			probeProgress = E('div', { style: 'width:100%' }, [
				E('div', { style: 'font-size:12px;color:var(--dz-primary);margin-top:6px' },
					'Выполняется замер' + (ps.server ? ': ' + ps.server + ' (' + ps.index + '/' + ps.total + ')' : '...')),
				E('div', { class: 'dz-progress' }, [
					E('div', { class: 'dz-progress-bar', style: 'width:' + pct + '%' })
				])
			]);
		}

		var shortEng = (eng.label || 'none').replace(/-pdk-.*$/, '');
		var header = E('div', { class: 'dz-card dz-header-bar' }, [
			E('div', { class: 'dz-meta' }, [
				st.running
					? E('span', { title: 'PID ' + st.pid }, self.pill('Активен', 'dz-ok', true))
					: self.pill('Остановлен', 'dz-bad'),
				E('span', { title: eng.label || 'none' }, self.pill(shortEng, eng.tier === 'none' ? 'dz-warn' : 'dz-info')),
				eng.bypass_mark > 0
					? E('span', { title: 'fwmark ' + eng.bypass_mark }, self.pill('Обход Podkop', 'dz-muted'))
					: '',
				st.storage_mode === 'ram_only'
					? self.pill('Только RAM', 'dz-info')
					: ''
			]),
			E('div', { class: 'dz-actions' }, [
				daySelect,
				E('button', {
					class: 'cbi-button cbi-button-action',
					disabled: st.probe_running ? 'disabled' : null,
					click: function() {
						fs.exec('/usr/bin/dozor', ['trigger-once']).then(function() {
							ui.addNotification(null, E('p', {}, 'Запущен внеочередной цикл замера.'), 'info');
							self.refreshStats(true);
						});
					}
				}, st.probe_running ? 'Проверка...' : 'Проверить'),
				E('button', {
					class: 'cbi-button',
					click: function() { self.runServicesModal(''); }
				}, 'Сервисы'),
				E('button', {
					class: 'cbi-button',
					click: function() { self.runSpeedtestModal(''); }
				}, 'Скорость'),
				E('button', {
					class: 'cbi-button ' + (st.running ? 'cbi-button-reset' : 'cbi-button-apply'),
					click: function() {
						runBtn('/etc/init.d/dozor', [st.running ? 'stop' : 'start'],
							st.running ? 'Служба остановлена.' : 'Служба запущена.');
					}
				}, st.running ? 'Стоп' : 'Старт')
			]),
			probeProgress
		]);

		var kpis = E('div', { class: 'dz-kpis' }, [
			E('div', { class: 'dz-kpi' }, [
				E('div', { class: 'dz-kpi-label' }, 'Серверы'),
				E('div', { class: 'dz-kpi-val' }, stableCnt + ' из ' + summary.length),
				E('div', { class: 'dz-kpi-sub' }, 'стабильны за ' + self.days + ' дн.')
			]),
			E('div', { class: 'dz-kpi' }, [
				E('div', { class: 'dz-kpi-label' }, 'Доступность'),
				E('div', { class: 'dz-kpi-val' }, avgUptime),
				E('div', { class: 'dz-kpi-sub' }, 'средняя по транспортам' + (totalStalls > 0 ? ' · 16 КБ сбоев: ' + totalStalls : ''))
			]),
			E('div', { class: 'dz-kpi' }, [
				E('div', { class: 'dz-kpi-label' }, 'Интервал'),
				E('div', { class: 'dz-kpi-val' }, Math.round((st.interval_sec || 720) / 60) + ' мин'),
				E('div', { class: 'dz-kpi-sub' }, 'разброс ±' + (st.jitter_pct || 30) + '% · ' + (st.payload_min_kb || 40) + '–' + (st.payload_max_kb || 95) + ' КБ')
			]),
			E('div', { class: 'dz-kpi' }, [
				E('div', { class: 'dz-kpi-label' }, 'Хранилище'),
				E('div', { class: 'dz-kpi-val' }, 'RAM ' + (st.ram_kb || 0) + ' КБ'),
				E('div', { class: 'dz-kpi-sub' }, st.storage_mode === 'ram_only'
					? ('Флеш отключён · ' + (st.ram_records || 0) + ' замеров')
					: ('Флеш ' + (st.flash_kb || 0) + ' КБ · ' + (st.ram_records || 0) + ' замеров'))
			])
		]);

		/* Determine active transport columns across all servers */
		var activeCols = TRANSPORT_META.filter(function(m) {
			if (m.key === 'ping') return false;
			return summary.some(function(s) { return s[m.key + '_pct'] !== null && s[m.key + '_pct'] !== undefined; });
		});

		var summaryRows = summary.map(function(s) {
			var vCls = s.level === 'ok' ? 'dz-ok' : (s.level === 'warn' ? 'dz-warn' : (s.level === 'bad' ? 'dz-bad' : 'dz-muted'));
			var hbCells = (s.heatbar || []).map(function(h) {
				var rangeStr = (h.n && h.n > 1 && h.ts_start)
					? (self.fmtLocalTime(h.ts_start) + ' .. ' + self.fmtLocalTime(h.ts) + ' (' + h.n + ' зам.)')
					: self.fmtLocalTime(h.ts);
				var tip = rangeStr + ': ' + (h.s === 2 ? 'OK' : (h.s === 1 ? 'Частичный сбой' : 'Сбой'));
				return E('span', { class: 'dz-hb-cell dz-hb-' + h.s, title: tip });
			});

			var cells = [
				E('td', {}, [ E('strong', {}, s.name), E('span', { class: 'dz-sub' }, s.host + ' · ' + s.count + ' зам.') ]),
				E('td', {}, self.pctPill(s.ping_pct, s.avg_rtt))
			];
			activeCols.forEach(function(col) {
				cells.push(E('td', {}, self.pctPill(s[col.key + '_pct'], s[col.key + '_ms'])));
			});
			cells.push(E('td', {}, E('div', { class: 'dz-heatbar' }, hbCells)));
			cells.push(E('td', {}, self.pill(s.verdict, vCls)));
			cells.push(E('td', {}, E('div', { class: 'dz-actions' }, [
				E('button', {
					class: 'cbi-button dz-btn-sm',
					title: 'Тест скорости 1 МБ',
					click: function() { self.runSpeedtestModal(s.name); }
				}, '1 МБ'),
				E('button', {
					class: 'cbi-button dz-btn-sm',
					title: 'Проверить настроенные сервисы через сервер',
					click: function() { self.runServicesModal(s.name); }
				}, 'Сервисы')
			])));
			return E('tr', {}, cells);
		});

		if (summaryRows.length === 0) {
			summaryRows.push(E('tr', {}, [
				E('td', { colspan: String(5 + activeCols.length), style: 'text-align:center;color:var(--dz-text-muted);padding:18px' },
					'За выбранный период данных нет. Добавьте серверы на вкладке «Серверы и подписки» и нажмите «Проверить».')
			]));
		}

		var headCells = [
			E('th', {}, 'Сервер'),
			E('th', { title: 'Чистый сетевой ICMP RTT до сервера' }, 'Ping')
		];
		activeCols.forEach(function(col) { headCells.push(E('th', { title: 'Аптайм и среднее время полного цикла: запуск движка + рукопожатие + загрузка 40–95 КБ' }, col.label)); });
		headCells.push(E('th', {}, 'Лента (' + self.days + ' дн.)'));
		headCells.push(E('th', {}, 'Статус'));
		headCells.push(E('th', {}, 'Тест'));

		var summaryCard = E('div', { class: 'dz-card' }, [
			E('h3', {}, [
				E('span', {}, 'Серверы'),
				E('span', { style: 'font-size:12px;font-weight:400;color:var(--dz-text-muted)' },
					st.last_ts ? ('Последний замер: ' + self.fmtShortTime(st.last_ts)) : '')
			]),
			E('div', { class: 'dz-scroll' }, [
				E('table', { class: 'dz-table' }, [
					E('thead', {}, E('tr', {}, headCells)),
					E('tbody', {}, summaryRows)
				])
			])
		]);

		var svcData = data.services;
		var svcCard = (svcData && svcData.results && svcData.results.length > 0 && Array.isArray(svcData.results[0].items))
			? E('div', { class: 'dz-card' }, [
				E('h3', {}, [
					E('span', {}, 'Проверка сервисов'),
					E('div', { class: 'dz-actions' }, [
						E('span', { style: 'font-size:12px;font-weight:400;color:var(--dz-text-muted)' }, self.fmtLocalTime(svcData.checked_iso)),
						E('button', {
							class: 'cbi-button dz-btn-sm',
							click: function() { if (self.switchTabFn) self.switchTabFn('settings'); }
						}, 'Настроить'),
						E('button', {
							class: 'cbi-button dz-btn-sm',
							click: function() { self.runServicesModal(''); }
						}, 'Обновить')
					])
				]),
				self.buildServiceMatrixTable(svcData.results)
			])
			: '';

		var chartCard = self.buildLatencyChart(data);

		var failRows = failures.map(function(f) {
			return E('tr', {}, [
				E('td', {}, self.fmtLocalTime(f.ts)),
				E('td', {}, E('strong', {}, f.name)),
				E('td', {}, self.pill(TYPE_BADGES[f.check] || f.check, f.stall ? 'dz-bad' : 'dz-warn')),
				E('td', { style: 'white-space:normal' }, f.err)
			]);
		});

		var failCard = E('div', { class: 'dz-card' }, [
			E('h3', {}, 'Журнал сбоев и блоков 16 КБ (' + failures.length + ')'),
			failRows.length > 0
				? E('div', { class: 'dz-scroll' }, [
					E('table', { class: 'dz-table' }, [
						E('thead', {}, E('tr', {}, [
							E('th', {}, 'Время'),
							E('th', {}, 'Сервер'),
							E('th', {}, 'Проверка'),
							E('th', {}, 'Причина')
						])),
						E('tbody', {}, failRows)
					])
				])
				: E('p', { style: 'color:var(--dz-ok);margin:0' }, 'За выбранный период сбоев не зафиксировано.')
		]);

		var recentRows = recent.map(function(r) {
			var cells = [
				E('td', {}, self.fmtLocalTime(r.ts)),
				E('td', {}, E('strong', {}, r.name)),
				E('td', {}, self.probeCell(r.ping_ok, r.ping_ms))
			];
			activeCols.forEach(function(col) {
				cells.push(E('td', {}, self.probeCell(r[col.key + '_ok'], r[col.key + '_ms'])));
			});
			return E('tr', {}, cells);
		});

		var recentHeads = [ E('th', {}, 'Время'), E('th', {}, 'Сервер'), E('th', {}, 'Ping') ];
		activeCols.forEach(function(col) { recentHeads.push(E('th', {}, col.label)); });

		var recentBody = E('div', { class: 'dz-scroll', style: self.recentVisible ? '' : 'display:none' }, [
			E('table', { class: 'dz-table' }, [
				E('thead', {}, E('tr', {}, recentHeads)),
				E('tbody', {}, recentRows)
			])
		]);

		var recentToggleBtn = E('button', {
			class: 'cbi-button dz-btn-sm',
			click: function() {
				self.recentVisible = !self.recentVisible;
				recentBody.style.display = self.recentVisible ? '' : 'none';
				recentToggleBtn.textContent = self.recentVisible ? 'Скрыть' : 'Показать';
			}
		}, self.recentVisible ? 'Скрыть' : 'Показать');

		var recentCard = E('div', { class: 'dz-card' }, [
			E('h3', {}, [
				E('span', {}, 'Последние замеры (' + recentRows.length + ')'),
				recentToggleBtn
			]),
			recentBody
		]);

		var noEngineHint = eng.tier === 'none'
			? E('div', { class: 'dz-hint' }, 'Прокси-движок (sing-box или xray) не найден: выполняется базовый мониторинг Ping + HTTPS. Установите podkop-engine, sing-box или xray для полной проверки транспортов.')
			: '';

		return E('div', {}, [ header, noEngineHint, kpis, summaryCard, svcCard, chartCard, failCard, recentCard ]);
	},

	buildTargetsTab: function(rawTargetsText, data) {
		var self = this;
		var eng = (data && data.engine) || {};
		var structured = (data && data.targets) || [];

		/* 1. Quick Add Box */
		var quickInput = E('textarea', {
			id: 'dz-quick-input',
			class: 'dz-textarea',
			rows: '5',
			placeholder: 'Вставьте ссылки vless://, hy2://, trojan://, ss://, vpn:// (AmneziaVPN), конфиги [Interface]...[Peer] (AmneziaWG/WireGuard) или iface://awg0#Имя...'
		});
		var previewBox = E('div', { id: 'dz-preview-box', style: 'margin-top:10px' });

		var renderPreview = function() {
			previewBox.innerHTML = '';
			if (self.previewItems.length === 0) return;

			var rows = self.previewItems.map(function(it, idx) {
				var nameInp = E('input', {
					type: 'text',
					class: 'dz-input',
					style: 'width:150px',
					value: it.name,
					input: function(ev) { self.previewItems[idx].name = ev.target.value; }
				});
				return E('tr', {}, [
					E('td', {}, nameInp),
					E('td', { style: 'font-family:monospace' }, it.host || '—'),
					E('td', {}, self.pill(TYPE_BADGES[it.type] || it.type, it.valid ? 'dz-info' : 'dz-bad')),
					E('td', {}, it.valid ? self.pill('OK', 'dz-ok') : self.pill(it.error || 'Ошибка', 'dz-bad'))
				]);
			});

			previewBox.appendChild(E('div', { class: 'dz-scroll' }, [
				E('table', { class: 'dz-table' }, [
					E('thead', {}, E('tr', {}, [
						E('th', {}, 'Имя группы (можно изменить)'),
						E('th', {}, 'Хост / Endpoint'),
						E('th', {}, 'Транспорт'),
						E('th', {}, 'Статус')
					])),
					E('tbody', {}, rows)
				])
			]));
			previewBox.appendChild(E('div', { class: 'dz-actions', style: 'margin-top:10px' }, [
				E('button', {
					class: 'cbi-button cbi-button-save',
					click: function() {
						self.appendTargetsToFile(self.previewItems, false).then(function() {
							quickInput.value = '';
							self.previewItems = [];
							renderPreview();
						});
					}
				}, 'Добавить в мониторинг (' + self.previewItems.filter(function(x) { return x.valid; }).length + ')'),
				E('button', {
					class: 'cbi-button',
					click: function() { self.previewItems = []; renderPreview(); }
				}, 'Очистить предпросмотр')
			]));
		};

		var ifaceButtons = (eng.vpn_interfaces || []).map(function(dev) {
			return E('button', {
				type: 'button',
				class: 'cbi-button dz-btn-sm',
				click: function() {
					var link = 'iface://' + dev + '#' + dev.toUpperCase();
					quickInput.value = (quickInput.value ? quickInput.value.trim() + '\n' : '') + link;
					self.parseMixedInput(quickInput.value).then(function(res) {
						self.previewItems = res;
						renderPreview();
					});
				}
			}, '+ Интерфейс ' + dev);
		});

		var quickCard = E('div', { class: 'dz-card' }, [
			E('h3', {}, 'Быстрое добавление ссылок и AmneziaWG'),
			E('div', { class: 'dz-hint' },
				'Вставьте одну или несколько строк (как в podkop): ссылки сами сгруппируются по серверу и определят тип транспорта. Поддерживаются VLESS Reality/XHTTP, Hysteria2, Trojan, Shadowsocks, AmneziaVPN (vpn://) и WireGuard/AWG .conf.'),
			ifaceButtons.length > 0
				? E('div', { class: 'dz-actions', style: 'margin-bottom:8px' }, [
					E('span', { style: 'font-size:12px;color:var(--dz-text-muted)' }, 'Обнаружены интерфейсы:')
				].concat(ifaceButtons))
				: '',
			quickInput,
			E('div', { class: 'dz-actions', style: 'margin-top:10px' }, [
				E('button', {
					class: 'cbi-button cbi-button-action',
					click: function() {
						self.parseMixedInput(quickInput.value).then(function(res) {
							self.previewItems = res;
							renderPreview();
						});
					}
				}, 'Распознать и предпросмотреть')
			]),
			previewBox
		]);

		/* 2. Subscription Importer */
		var subUrlInput = E('input', {
			type: 'url',
			id: 'dz-sub-url',
			class: 'dz-input',
			style: 'flex:1;min-width:240px',
			placeholder: 'https://panel.example.com/sub/...'
		});
		var subProfileSelect = E('select', {
			class: 'dz-select',
			title: 'Профиль клиента для заголовков подписки (Remnawave HWID / формат)',
			change: function(ev) { self.subProfile = ev.target.value; }
		}, [
			E('option', { value: 'auto', selected: self.subProfile === 'auto' ? 'selected' : null }, 'Авто (Remnawave HWID)'),
			E('option', { value: 'happ', selected: self.subProfile === 'happ' ? 'selected' : null }, 'Happ + HWID'),
			E('option', { value: 'v2rayng', selected: self.subProfile === 'v2rayng' ? 'selected' : null }, 'v2rayNG + HWID'),
			E('option', { value: 'singbox', selected: self.subProfile === 'singbox' ? 'selected' : null }, 'Sing-box JSON + HWID'),
			E('option', { value: 'plain', selected: self.subProfile === 'plain' ? 'selected' : null }, 'Без HWID (обычный)')
		]);
		var subContainer = E('div', { id: 'dz-sub-container', style: 'margin-top:10px' });

		var renderSubList = function() {
			subContainer.innerHTML = '';
			if (self.subNotes && self.subNotes.length > 0) {
				subContainer.appendChild(E('div', { class: 'dz-actions', style: 'margin-bottom:8px' },
					self.subNotes.map(function(n) { return self.pill(n, 'dz-muted'); })
				));
			}
			if (self.subItems.length === 0) return;

			var filtered = self.subItems.filter(function(it) {
				if (!self.subSearch) return true;
				var q = self.subSearch.toLowerCase();
				return (it.name + ' ' + it.host + ' ' + it.type).toLowerCase().indexOf(q) >= 0;
			});

			var rows = filtered.map(function(it) {
				var cb = E('input', {
					type: 'checkbox',
					checked: it._selected ? 'checked' : null,
					change: function(ev) { it._selected = ev.target.checked; }
				});
				return E('tr', {}, [
					E('td', {}, cb),
					E('td', {}, E('strong', {}, self.subGroupOverride || it.name)),
					E('td', { style: 'font-family:monospace' }, it.host),
					E('td', {}, self.pill(TYPE_BADGES[it.type] || it.type, 'dz-info')),
					E('td', { style: 'color:var(--dz-text-muted);font-size:12px' }, it.remark || '—')
				]);
			});

			subContainer.appendChild(E('div', { class: 'dz-actions', style: 'margin-bottom:8px' }, [
				E('input', {
					type: 'text',
					class: 'dz-input',
					placeholder: 'Фильтр по имени/хосту...',
					value: self.subSearch,
					input: function(ev) { self.subSearch = ev.target.value; renderSubList(); }
				}),
				E('input', {
					type: 'text',
					class: 'dz-input',
					placeholder: 'Общее имя группы (опционально)',
					value: self.subGroupOverride,
					input: function(ev) { self.subGroupOverride = ev.target.value; renderSubList(); }
				}),
				E('button', {
					class: 'cbi-button dz-btn-sm',
					click: function() { filtered.forEach(function(x) { x._selected = true; }); renderSubList(); }
				}, 'Выбрать видимые'),
				E('button', {
					class: 'cbi-button dz-btn-sm',
					click: function() { filtered.forEach(function(x) { x._selected = false; }); renderSubList(); }
				}, 'Снять выбор')
			]));

			subContainer.appendChild(E('div', { class: 'dz-scroll', style: 'max-height:280px;overflow-y:auto' }, [
				E('table', { class: 'dz-table' }, [
					E('thead', {}, E('tr', {}, [
						E('th', {}, '✓'),
						E('th', {}, 'Сервер'),
						E('th', {}, 'Хост'),
						E('th', {}, 'Транспорт'),
						E('th', {}, 'Название в подписке')
					])),
					E('tbody', {}, rows)
				])
			]));

			var importSelected = function(replace) {
				var chosen = self.subItems.filter(function(x) { return x._selected; }).map(function(x) {
					return {
						name: self.subGroupOverride ? self.subGroupOverride.trim() : x.name,
						host: x.host,
						type: x.type,
						link: x.link,
						valid: x.valid
					};
				});
				self.appendTargetsToFile(chosen, replace).then(function() {
					self.subItems = [];
					renderSubList();
				});
			};

			subContainer.appendChild(E('div', { class: 'dz-actions', style: 'margin-top:10px' }, [
				E('button', { class: 'cbi-button cbi-button-save', click: function() { importSelected(false); } }, 'Импортировать выбранные (без дублей)'),
				E('button', { class: 'cbi-button cbi-button-reset', click: function() { importSelected(true); } }, 'Заменить весь список')
			]));
		};

		var subCard = E('div', { class: 'dz-card' }, [
			E('h3', {}, 'Импорт из подписки (Remnawave / 3x-ui / Marzban)'),
			E('p', { style: 'font-size:13px;color:var(--dz-text-muted);margin:0 0 10px 0' },
				'Подписка скачивается разово по нажатию кнопки (в фоне никогда не опрашивается). Можно выбрать только нужные серверы и транспорты.'),
			E('div', { class: 'dz-actions' }, [
				subUrlInput,
				subProfileSelect,
				E('button', {
					class: 'cbi-button cbi-button-action',
					click: function() {
						var u = subUrlInput.value.trim();
						if (!u) return;
						subContainer.innerHTML = 'Загрузка подписки...';
						fs.exec('/usr/bin/dozor', ['fetch-sub', u, subProfileSelect.value || 'auto']).then(function(res) {
							if (!res || !res.stdout) throw new Error((res && res.stderr) || 'Пустой ответ');
							var parsed = JSON.parse(res.stdout);
							self.subNotes = parsed.notes || [];
							if (!parsed.ok) {
								self.subItems = [];
								subContainer.innerHTML = '';
								subContainer.appendChild(E('div', { class: 'dz-hint', style: 'border-left-color:var(--dz-bad);color:var(--dz-bad)' }, parsed.error || 'Не удалось разобрать подписку'));
								ui.addNotification(null, E('p', {}, parsed.error || 'Не удалось разобрать подписку'), 'error');
								return;
							}
							self.subItems = (parsed.items || []).map(function(it) {
								it._selected = it.valid !== false;
								return it;
							});
							if (self.subItems.length === 0)
								ui.addNotification(null, E('p', {}, 'В подписке не найдено поддерживаемых ссылок.'), 'warning');
							renderSubList();
						}).catch(function(err) {
							subContainer.innerHTML = '';
							subContainer.appendChild(E('div', { class: 'dz-hint', style: 'border-left-color:var(--dz-bad);color:var(--dz-bad)' }, 'Ошибка подписки: ' + err.message));
							ui.addNotification(null, E('p', {}, 'Ошибка подписки: ' + err.message), 'error');
						});
					}
				}, 'Загрузить ноды')
			]),
			subContainer
		]);

		/* 3. Visual Server Cards */
		var cards = structured.map(function(srv) {
			var chips = (srv.items || []).map(function(item) {
				return E('span', { class: 'dz-chip' }, [
					TYPE_BADGES[item.type] || item.type,
					E('button', {
						type: 'button',
						class: 'dz-chip-del',
						title: 'Удалить транспорт',
						click: function() { self.removeTargetItem(srv.name, item.type, item.value); }
					}, '×')
				]);
			});

			return E('div', { class: 'dz-srv-card' }, [
				E('div', { class: 'dz-srv-head' }, [
					E('div', {}, [
						E('div', { class: 'dz-srv-name' }, srv.name),
						E('div', { class: 'dz-srv-host' }, srv.host)
					]),
					E('div', { class: 'dz-actions' }, [
						E('button', {
							class: 'cbi-button dz-btn-sm',
							click: function() { self.runSpeedtestModal(srv.name); }
						}, '⚡ 1 МБ'),
						E('button', {
							class: 'cbi-button cbi-button-reset dz-btn-sm',
							click: function() { self.removeTargetItem(srv.name, null, null); }
						}, 'Удалить')
					])
				]),
				E('div', { class: 'dz-chips' }, chips)
			]);
		});

		var cardsSection = E('div', { class: 'dz-card' }, [
			E('h3', {}, 'Настроенные серверы (' + structured.length + ')'),
			cards.length > 0
				? E('div', { class: 'dz-srv-grid' }, cards)
				: E('p', { style: 'color:var(--dz-text-muted);margin:0' }, 'Серверы ещё не добавлены.')
		]);

		/* 4. Raw targets.conf Editor */
		var rawTextarea = E('textarea', {
			id: 'dz-targets-editor',
			class: 'dz-textarea',
			rows: '15',
			spellcheck: 'false'
		}, rawTargetsText || '');
		var checkOut = E('pre', { id: 'dz-check-output', class: 'dz-output', style: 'display:none' }, '');

		var runRawCheck = function(saveFirst) {
			checkOut.style.display = 'block';
			checkOut.textContent = saveFirst ? 'Сохранение и проверка...' : 'Проверка конфигурации...';
			var cleanText = rawTextarea.value.replace(/\r\n/g, '\n');
			var p = saveFirst ? fs.write('/etc/dozor/targets.conf', cleanText) : Promise.resolve();
			p.then(function() {
				return fs.exec('/usr/bin/dozor', ['check-config']);
			}).then(function(res) {
				checkOut.textContent = ((res.stdout || '') + (res.stderr ? '\n' + res.stderr : '')).trim() || 'OK';
				checkOut.style.borderColor = res.code === 0 ? 'var(--dz-ok)' : 'var(--dz-bad)';
				ui.addNotification(null, E('p', {}, res.code === 0
					? 'Конфиг сохранён и проверен без ошибок.'
					: 'Найдены ошибки — проверьте вывод ниже.'), res.code === 0 ? 'info' : 'warning');
				if (saveFirst && res.code === 0)
					self.refreshStats(true);
			});
		};

		var rawBody = E('div', { style: self.rawVisible ? '' : 'display:none;margin-top:12px' }, [
			rawTextarea,
			E('div', { class: 'dz-actions', style: 'margin-top:10px' }, [
				E('button', { class: 'cbi-button cbi-button-save', click: function() { runRawCheck(true); } }, 'Сохранить и проверить'),
				E('button', { class: 'cbi-button cbi-button-action', click: function() { runRawCheck(false); } }, 'Только проверить'),
				E('button', {
					class: 'cbi-button',
					click: function() {
						fs.read('/etc/dozor/targets.conf').then(function(t) { rawTextarea.value = t; });
					}
				}, 'Перечитать файл')
			]),
			checkOut
		]);

		var rawCard = E('div', { class: 'dz-card' }, [
			E('h3', {}, [
				E('span', {}, 'Расширенный редактор (/etc/dozor/targets.conf)'),
				E('button', {
					class: 'cbi-button dz-btn-sm',
					click: function() {
						self.rawVisible = !self.rawVisible;
						rawBody.style.display = self.rawVisible ? '' : 'none';
					}
				}, self.rawVisible ? 'Скрыть' : 'Открыть редактор')
			]),
			rawBody
		]);

		return E('div', {}, [ E('div', { class: 'dz-grid-2' }, [ quickCard, subCard ]), cardsSection, rawCard ]);
	},

	parseSettingsText: function(txt) {
		var map = {};
		(txt || '').replace(/\r/g, '').split('\n').forEach(function(l) {
			var s = l.trim();
			if (!s || s.charAt(0) === '#') return;
			var eq = s.indexOf('=');
			if (eq < 1) return;
			var k = s.slice(0, eq).trim();
			var v = s.slice(eq + 1).trim();
			if ((v.charAt(0) === '"' && v.charAt(v.length - 1) === '"') ||
			    (v.charAt(0) === "'" && v.charAt(v.length - 1) === "'"))
				v = v.slice(1, -1);
			map[k] = v;
		});
		return map;
	},

	buildSettingsTab: function(settingsText, data) {
		var self = this;
		var s = self.parseSettingsText(settingsText);
		var val = function(k, def) { return s[k] !== undefined ? s[k] : def; };

		var defaultSvc = 'YouTube|https://www.youtube.com/generate_204,Instagram|https://i.instagram.com/robots.txt,Telegram|https://api.telegram.org';
		var svcList = val('SERVICE_TARGETS', defaultSvc).split(',').map(function(entry) {
			var parts = entry.split('|');
			return {
				label: (parts[0] || '').trim(),
				url: parts.slice(1).join('|').trim()
			};
		}).filter(function(it) { return it.label && it.url; });
		if (svcList.length === 0) {
			svcList = [
				{ label: 'YouTube', url: 'https://www.youtube.com/generate_204' },
				{ label: 'Instagram', url: 'https://i.instagram.com/robots.txt' },
				{ label: 'Telegram', url: 'https://api.telegram.org' }
			];
		}

		var svcRowsWrap = E('div', {});
		var renderSvcRows = function() {
			svcRowsWrap.innerHTML = '';
			svcList.forEach(function(item, idx) {
				var lblInp = E('input', {
					type: 'text',
					class: 'dz-input',
					placeholder: 'Название',
					value: item.label,
					input: function(ev) { svcList[idx].label = ev.target.value; }
				});
				var urlInp = E('input', {
					type: 'url',
					class: 'dz-input',
					placeholder: 'https://...',
					value: item.url,
					input: function(ev) { svcList[idx].url = ev.target.value; }
				});
				var delBtn = E('button', {
					type: 'button',
					class: 'cbi-button cbi-button-reset dz-btn-sm',
					click: function() { svcList.splice(idx, 1); renderSvcRows(); }
				}, 'Удалить');
				svcRowsWrap.appendChild(E('div', { class: 'dz-svc-row' }, [ lblInp, urlInp, delBtn ]));
			});
		};
		renderSvcRows();

		var addPreset = function(label, url) {
			if (!svcList.some(function(x) { return x.url === url; })) {
				svcList.push({ label: label, url: url });
				renderSvcRows();
			}
		};

		var fields = {
			INTERVAL_SEC: E('input', { type: 'number', min: '60', max: '7200', class: 'dz-input', value: val('INTERVAL_SEC', '720') }),
			JITTER_PCT: E('input', { type: 'number', min: '0', max: '50', class: 'dz-input', value: val('JITTER_PCT', '30') }),
			PAYLOAD_MIN_KB: E('input', { type: 'number', min: '20', max: '512', class: 'dz-input', value: val('PAYLOAD_MIN_KB', '40') }),
			PAYLOAD_MAX_KB: E('input', { type: 'number', min: '20', max: '1024', class: 'dz-input', value: val('PAYLOAD_MAX_KB', '95') }),
			PAYLOAD_URL_TEMPLATE: E('input', { type: 'text', class: 'dz-input', value: val('PAYLOAD_URL_TEMPLATE', 'https://speed.cloudflare.com/__down?bytes={BYTES}') }),
			SPEEDTEST_BYTES: E('input', { type: 'number', min: '131072', max: '10485760', class: 'dz-input', value: val('SPEEDTEST_BYTES', '1048576') }),
			STORAGE_MODE: E('select', { class: 'dz-select' }, [
				E('option', { value: 'hybrid', selected: val('STORAGE_MODE', 'hybrid') === 'hybrid' ? 'selected' : null }, 'RAM + сжатый сброс на флеш'),
				E('option', { value: 'ram_only', selected: val('STORAGE_MODE', 'hybrid') === 'ram_only' ? 'selected' : null }, 'Только RAM (0 записей на флеш)')
			]),
			FLUSH_INTERVAL_SEC: E('input', { type: 'number', min: '300', max: '86400', class: 'dz-input', value: val('FLUSH_INTERVAL_SEC', '21600') }),
			RETENTION_DAYS: E('input', { type: 'number', min: '1', max: '30', class: 'dz-input', value: val('RETENTION_DAYS', '30') }),
			PODKOP_BYPASS_MODE: E('select', { class: 'dz-select' }, [
				E('option', { value: 'auto', selected: val('PODKOP_BYPASS_MODE', 'auto') === 'auto' ? 'selected' : null }, 'Авто (если найден Podkop)'),
				E('option', { value: 'off', selected: val('PODKOP_BYPASS_MODE', 'auto') === 'off' ? 'selected' : null }, 'Выключен'),
				E('option', { value: 'custom', selected: val('PODKOP_BYPASS_MODE', 'auto') === 'custom' ? 'selected' : null }, 'Свой fwmark')
			]),
			PODKOP_BYPASS_MARK: E('input', { type: 'number', min: '0', class: 'dz-input', value: val('PODKOP_BYPASS_MARK', '2097152') }),
			ENGINE_MODE: E('select', { class: 'dz-select' }, [
				E('option', { value: 'auto', selected: val('ENGINE_MODE', 'auto') === 'auto' ? 'selected' : null }, 'Авто (sing-box → xray → Ping)'),
				E('option', { value: 'sing-box', selected: val('ENGINE_MODE', 'auto') === 'sing-box' ? 'selected' : null }, 'Только sing-box'),
				E('option', { value: 'xray', selected: val('ENGINE_MODE', 'auto') === 'xray' ? 'selected' : null }, 'Только xray'),
				E('option', { value: 'none', selected: val('ENGINE_MODE', 'auto') === 'none' ? 'selected' : null }, 'Только Ping + HTTPS')
			]),
			TRANSPORT_CHECK_ENABLED: E('input', { type: 'checkbox', checked: val('TRANSPORT_CHECK_ENABLED', '1') === '1' ? 'checked' : null }),
			PING_ENABLED: E('input', { type: 'checkbox', checked: val('PING_ENABLED', '1') === '1' ? 'checked' : null }),
			SSH_ENABLED: E('input', { type: 'checkbox', checked: val('SSH_ENABLED', '0') === '1' ? 'checked' : null }),
			AUTOSTART_ENABLED: E('input', { type: 'checkbox', checked: (data && data.status && data.status.autostart) ? 'checked' : null })
		};

		var fieldBox = function(lbl, el, hint) {
			return E('div', { class: 'dz-field' }, [
				E('label', {}, lbl),
				el,
				hint ? E('span', { class: 'dz-sub' }, hint) : ''
			]);
		};

		var saveSettings = function() {
			var cleanSvc = svcList.map(function(it) {
				return {
					label: it.label.replace(/[,|\r\n]/g, ' ').trim(),
					url: it.url.replace(/[,\r\n]/g, '').trim()
				};
			}).filter(function(it) { return it.label && it.url; })
			  .map(function(it) { return it.label + '|' + it.url; })
			  .join(',');

			var lines = [
				'# DoZor configuration (saved via LuCI)',
				'INTERVAL_SEC=' + Math.max(60, parseInt(fields.INTERVAL_SEC.value, 10) || 720),
				'JITTER_PCT=' + Math.min(50, Math.max(0, parseInt(fields.JITTER_PCT.value, 10) || 0)),
				'PAYLOAD_MIN_KB=' + Math.max(20, parseInt(fields.PAYLOAD_MIN_KB.value, 10) || 40),
				'PAYLOAD_MAX_KB=' + Math.max(20, parseInt(fields.PAYLOAD_MAX_KB.value, 10) || 95),
				'MIN_BYTES=32768',
				'PAYLOAD_URL_TEMPLATE="' + (fields.PAYLOAD_URL_TEMPLATE.value.trim() || 'https://speed.cloudflare.com/__down?bytes={BYTES}') + '"',
				'INTER_TRANSPORT_DELAY_MIN=' + val('INTER_TRANSPORT_DELAY_MIN', '1'),
				'INTER_TRANSPORT_DELAY_MAX=' + val('INTER_TRANSPORT_DELAY_MAX', '3'),
				'SPEEDTEST_BYTES=' + Math.max(65536, parseInt(fields.SPEEDTEST_BYTES.value, 10) || 1048576),
				'SERVICE_TARGETS="' + (cleanSvc || defaultSvc) + '"',
				'TRANSPORT_CHECK_ENABLED=' + (fields.TRANSPORT_CHECK_ENABLED.checked ? '1' : '0'),
				'PING_ENABLED=' + (fields.PING_ENABLED.checked ? '1' : '0'),
				'PING_COUNT=' + val('PING_COUNT', '3'),
				'HTTPS_ENABLED=' + val('HTTPS_ENABLED', '1'),
				'HTTPS_TIMEOUT_SEC=' + val('HTTPS_TIMEOUT_SEC', '8'),
				'SSH_ENABLED=' + (fields.SSH_ENABLED.checked ? '1' : '0'),
				'SSH_TIMEOUT_SEC=' + val('SSH_TIMEOUT_SEC', '5'),
				'TRANSPORT_TIMEOUT_SEC=' + val('TRANSPORT_TIMEOUT_SEC', '18'),
				'STORAGE_MODE="' + fields.STORAGE_MODE.value + '"',
				'FLUSH_INTERVAL_SEC=' + Math.max(300, parseInt(fields.FLUSH_INTERVAL_SEC.value, 10) || 21600),
				'RETENTION_DAYS=' + Math.min(30, Math.max(1, parseInt(fields.RETENTION_DAYS.value, 10) || 30)),
				'PODKOP_BYPASS_MODE="' + fields.PODKOP_BYPASS_MODE.value + '"',
				'PODKOP_BYPASS_MARK=' + (parseInt(fields.PODKOP_BYPASS_MARK.value, 10) || 0),
				'ENGINE_MODE="' + fields.ENGINE_MODE.value + '"',
				'GITHUB_REPO="' + val('GITHUB_REPO', 'Tekkerr/openwrt-dozor') + '"',
				'RAM_DIR="' + val('RAM_DIR', '/tmp/dozor') + '"',
				'FLASH_DIR="' + val('FLASH_DIR', '/etc/dozor/data') + '"',
				'TARGETS_FILE="' + val('TARGETS_FILE', '/etc/dozor/targets.conf') + '"',
				''
			];
			fs.write('/etc/dozor/settings.conf', lines.join('\n')).then(function() {
				return fs.exec('/etc/init.d/dozor', [fields.AUTOSTART_ENABLED.checked ? 'enable' : 'disable']);
			}).then(function() {
				var running = data && data.status && data.status.running;
				return running ? fs.exec('/etc/init.d/dozor', ['restart']) : Promise.resolve();
			}).then(function() {
				ui.addNotification(null, E('p', {}, 'Настройки сохранены и применены.'), 'info');
				self.refreshStats(true);
			}).catch(function(err) {
				ui.addNotification(null, E('p', {}, 'Ошибка сохранения: ' + err.message), 'error');
			});
		};

		return E('div', {}, [
			E('div', { class: 'dz-card' }, [
				E('h3', {}, 'Сайты для проверки сервисов'),
				E('p', { style: 'font-size:13px;color:var(--dz-text-muted);margin:0 0 10px 0' },
					'Эти URL проверяются через прокси при нажатии кнопки «Сервисы». Можно добавить любые свои сайты или API.'),
				svcRowsWrap,
				E('div', { class: 'dz-actions', style: 'margin-top:8px' }, [
					E('button', { type: 'button', class: 'cbi-button cbi-button-action dz-btn-sm', click: function() { svcList.push({ label: '', url: 'https://' }); renderSvcRows(); } }, '+ Добавить сайт'),
					E('button', { type: 'button', class: 'cbi-button dz-btn-sm', click: function() { addPreset('YouTube', 'https://www.youtube.com/generate_204'); } }, '+ YouTube'),
					E('button', { type: 'button', class: 'cbi-button dz-btn-sm', click: function() { addPreset('Instagram', 'https://i.instagram.com/robots.txt'); } }, '+ Instagram'),
					E('button', { type: 'button', class: 'cbi-button dz-btn-sm', click: function() { addPreset('Telegram', 'https://api.telegram.org'); } }, '+ Telegram'),
					E('button', { type: 'button', class: 'cbi-button dz-btn-sm', click: function() { addPreset('ChatGPT', 'https://chatgpt.com'); } }, '+ ChatGPT'),
					E('button', { type: 'button', class: 'cbi-button dz-btn-sm', click: function() { addPreset('IPv6', 'https://[2606:4700:4700::1111]/cdn-cgi/trace'); } }, '+ IPv6')
				])
			]),
			E('div', { class: 'dz-card' }, [
				E('h3', {}, 'Режим проверок и анти-DPI'),
				E('div', { class: 'dz-form-grid' }, [
					fieldBox('Базовый интервал (сек)', fields.INTERVAL_SEC, 'Рекомендуется 600–900 сек (10–15 мин)'),
					fieldBox('Случайный разброс (%)', fields.JITTER_PCT, 'Чтобы трафик не шёл по строгому таймеру'),
					fieldBox('Мин. размер блока (КБ)', fields.PAYLOAD_MIN_KB, 'Выше 16 КБ порога ТСПУ (по умолчанию 40 КБ)'),
					fieldBox('Макс. размер блока (КБ)', fields.PAYLOAD_MAX_KB, 'По умолчанию 95 КБ'),
					fieldBox('URL тестового блока', fields.PAYLOAD_URL_TEMPLATE, '{BYTES} заменяется на случайный размер'),
					fieldBox('Размер Speedtest (байт)', fields.SPEEDTEST_BYTES, '1048576 = 1 МБ (только по кнопке)')
				]),
				E('div', { class: 'dz-actions', style: 'margin-top:14px;gap:18px' }, [
					E('label', { style: 'display:inline-flex;align-items:center;gap:6px;cursor:pointer' }, [ fields.TRANSPORT_CHECK_ENABLED, 'Проверять прокси-транспорты (40–95 КБ)' ]),
					E('label', { style: 'display:inline-flex;align-items:center;gap:6px;cursor:pointer' }, [ fields.PING_ENABLED, 'Ping (ICMP)' ]),
					E('label', { style: 'display:inline-flex;align-items:center;gap:6px;cursor:pointer' }, [ fields.SSH_ENABLED, 'SSH порт 22' ]),
					E('label', { style: 'display:inline-flex;align-items:center;gap:6px;cursor:pointer' }, [ fields.AUTOSTART_ENABLED, 'Автозапуск при старте роутера' ])
				])
			]),
			E('div', { class: 'dz-card' }, [
				E('h3', {}, 'Движок, обход Podkop и хранилище'),
				E('div', { class: 'dz-form-grid' }, [
					fieldBox('Режим хранения', fields.STORAGE_MODE, '«Только RAM» исключает запись на флеш'),
					fieldBox('Сброс на флеш (сек)', fields.FLUSH_INTERVAL_SEC, 'По умолчанию 21600 (6 часов)'),
					fieldBox('Срок хранения (дней)', fields.RETENTION_DAYS, 'От 1 до 30 дней'),
					fieldBox('Обход Podkop', fields.PODKOP_BYPASS_MODE, 'Автоматически читает метку из PodkopTable'),
					fieldBox('Значение fwmark', fields.PODKOP_BYPASS_MARK, 'Для podkop по умолчанию 2097152'),
					fieldBox('Прокси-движок', fields.ENGINE_MODE, 'Автодетекция подстраивается под систему')
				]),
				E('div', { class: 'dz-actions', style: 'margin-top:16px' }, [
					E('button', { class: 'cbi-button cbi-button-save', click: saveSettings }, 'Сохранить настройки'),
					E('button', {
						class: 'cbi-button cbi-button-action',
						click: function() {
							fs.exec('/usr/bin/dozor', ['check-update', '--force']).then(function(res) {
								if (res && res.stdout) {
									self.updateInfo = JSON.parse(res.stdout);
									self.updateDismissed = false;
									self.renderUpdateBanner();
									ui.addNotification(null, E('p', {}, self.updateInfo.update_available
										? 'Доступна новая версия: ' + self.updateInfo.latest
										: 'У вас актуальная версия (' + (self.updateInfo.current || '') + ').'), 'info');
								}
							});
						}
					}, 'Проверить обновления'),
					E('button', {
						class: 'cbi-button cbi-button-reset',
						click: function() {
							fs.exec('/usr/bin/dozor', ['clear-data']).then(function() {
								ui.addNotification(null, E('p', {}, 'История замеров очищена.'), 'info');
								self.refreshStats(true);
							});
						}
					}, 'Очистить историю')
				])
			])
		]);
	},

	renderUpdateBanner: function() {
		var box = document.getElementById('dz-update-slot');
		if (!box) return;
		box.innerHTML = '';
		var info = this.updateInfo;
		if (!info || !info.update_available || this.updateDismissed) return;
		var self = this;
		box.appendChild(E('div', { class: 'dz-update-banner' }, [
			E('div', {}, [
				E('strong', {}, 'Доступна новая версия DoZor: ' + info.latest),
				E('span', { style: 'margin-left:8px;color:var(--dz-text-muted);font-size:12px' }, '(текущая: ' + info.current + ')')
			]),
			E('div', { class: 'dz-actions' }, [
				E('a', { class: 'cbi-button cbi-button-action dz-btn-sm', href: info.url, target: '_blank', rel: 'noopener' }, 'Список изменений'),
				E('button', { class: 'cbi-button dz-btn-sm', click: function() { self.updateDismissed = true; box.innerHTML = ''; } }, 'Скрыть')
			])
		]));
	},

	renderStatsInto: function(data) {
		var statsPane = document.getElementById('dz-stats-pane');
		if (!statsPane || !data) return;
		statsPane.innerHTML = '';
		statsPane.appendChild(this.buildHeaderAndStats(data));
	},

	refreshStats: function(force) {
		var self = this;
		if (self.busy && !force)
			return Promise.resolve();

		return fs.exec('/usr/bin/dozor', ['json-summary', String(self.days)]).then(function(res) {
			var data = self.parseSummary(res);
			self.lastData = data;
			if (self.activeTab === 'stats')
				self.renderStatsInto(data);
		}).catch(function() {});
	},

	render: function(results) {
		var self = this;
		self.injectStyles();

		var data = null;
		var parseErr = null;
		try {
			data = self.parseSummary(results[0]);
			self.lastData = data;
		} catch (e) {
			parseErr = e.message;
		}
		var targetsText = results[1] || '';
		var settingsText = results[2] || '';
		try {
			if (results[3] && results[3].stdout)
				self.updateInfo = JSON.parse(results[3].stdout);
		} catch (e2) {}

		var statsPane = E('div', { id: 'dz-stats-pane' },
			parseErr
				? E('div', { class: 'dz-card', style: 'color:var(--dz-bad)' }, 'Ошибка загрузки данных: ' + parseErr)
				: self.buildHeaderAndStats(data)
		);
		var targetsPane = E('div', { id: 'dz-targets-pane', style: 'display:none' }, self.buildTargetsTab(targetsText, data));
		var settingsPane = E('div', { id: 'dz-settings-pane', style: 'display:none' }, self.buildSettingsTab(settingsText, data));

		var btnStats, btnTargets, btnSettings;
		var switchTab = function(tab) {
			self.activeTab = tab;
			btnStats.className = 'dz-tab-btn' + (tab === 'stats' ? ' active' : '');
			btnTargets.className = 'dz-tab-btn' + (tab === 'targets' ? ' active' : '');
			btnSettings.className = 'dz-tab-btn' + (tab === 'settings' ? ' active' : '');
			statsPane.style.display = tab === 'stats' ? '' : 'none';
			targetsPane.style.display = tab === 'targets' ? '' : 'none';
			settingsPane.style.display = tab === 'settings' ? '' : 'none';
			if (tab === 'stats')
				self.refreshStats(true);
			else if (tab === 'targets' && self.lastData) {
				fs.read('/etc/dozor/targets.conf').catch(function() { return ''; }).then(function(t) {
					targetsPane.innerHTML = '';
					targetsPane.appendChild(self.buildTargetsTab(t, self.lastData));
				});
			}
		};
		self.switchTabFn = switchTab;

		btnStats = E('button', { class: 'dz-tab-btn active', click: function() { switchTab('stats'); } }, 'Обзор и графики');
		btnTargets = E('button', { class: 'dz-tab-btn', click: function() { switchTab('targets'); } }, 'Серверы и подписки');
		btnSettings = E('button', { class: 'dz-tab-btn', click: function() { switchTab('settings'); } }, 'Настройки');

		if (!self.pollRegistered) {
			self.pollRegistered = true;
			var tick = 0;
			poll.add(function() {
				tick++;
				var fast = self.lastData && self.lastData.status && self.lastData.status.probe_running;
				if (fast || tick % 4 === 0)
					return self.refreshStats(false);
				return Promise.resolve();
			}, 5);
		}

		var root = E('div', { id: 'dz-app' }, [
			E('div', { class: 'dz-title-row' }, [
				E('h2', {}, [
					E('span', {}, [ 'Do', E('span', { style: 'color:var(--dz-primary);font-size:1.12em' }, 'Z'), 'or' ]),
					E('span', { class: 'dz-ver-chip' }, 'v' + ((data && data.version) || '0.1.0'))
				])
			]),
			E('div', { id: 'dz-update-slot' }),
			E('div', { class: 'dz-tabs' }, [ btnStats, btnTargets, btnSettings ]),
			statsPane,
			targetsPane,
			settingsPane
		]);

		setTimeout(function() { self.renderUpdateBanner(); }, 0);
		return root;
	}
});
