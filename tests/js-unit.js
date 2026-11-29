'use strict';
const fs = require('fs');
const vm = require('vm');
const zlib = require('zlib');

let captured = null;
const execCalls = [];
function mockEl(tag, attrs, children) {
	return { tag, attrs: attrs || {}, children, style: {}, innerHTML: '', textContent: '', appendChild: () => {} };
}
const sandbox = {
	E: mockEl,
	ui: { addNotification: () => {}, showModal: () => {}, hideModal: () => {} },
	document: { getElementById: () => ({}), head: { appendChild: () => {} } },
	view: { extend: (obj) => { captured = obj; return obj; } },
	fs: {
		exec: (bin, args) => {
			execCalls.push({ bin, args });
			if (args[0] === 'check-services') {
				return Promise.resolve({
					code: 0,
					stdout: JSON.stringify({
						results: [{
							server: args[1] || 'S1',
							transport: 'reality',
							items: [{ label: 'YouTube', url: 'https://www.youtube.com/generate_204', ok: true, ms: 320 }],
							verdict: 'Работает',
							level: 'ok'
						}]
					})
				});
			}
			return Promise.resolve({ code: 0, stdout: '{"summary":[]}' });
		}
	},
	poll: {},
	URLSearchParams,
	TextEncoder,
	TextDecoder,
	DecompressionStream,
	Response,
	Uint8Array,
	atob,
	btoa,
	setTimeout
};

const code = fs.readFileSync('luci-app-dozor/htdocs/luci-static/resources/view/dozor/dashboard.js', 'utf8');
vm.runInNewContext('(function(){\n' + code + '\n})()', sandbox);

function assert(cond, msg) {
	if (!cond) throw new Error('JS TEST FAILED: ' + msg);
}

async function main() {
	const p1 = captured.parseClientLink('vless://00000000-0000-0000-0000-000000000000@198.51.100.10:443?security=reality&type=tcp#DE-1%20Reality');
	assert(p1 && p1.name === 'DE-1' && p1.type === 'reality' && p1.valid, 'VLESS Reality parse');

	const p2 = captured.parseClientLink('vless://00000000-0000-0000-0000-000000000000@198.51.100.10:8443?security=tls&type=xhttp&path=%2Fxhttp#DE-1%20XHTTP');
	assert(p2 && p2.name === 'DE-1' && p2.type === 'xhttp' && p2.valid, 'VLESS XHTTP parse');

	const p3 = captured.parseClientLink('hy2://pass@203.0.113.20:443?sni=nl1.example.com#NL-1%20HY2');
	assert(p3 && p3.name === 'NL-1' && p3.type === 'hy2' && p3.valid, 'Hysteria2 parse');

	// Test AmneziaVPN vpn:// qCompress (4-byte BE size + zlib deflate) + base64url decoding
	const amneziaObj = {
		description: 'Amnezia-DE',
		containers: [{
			awg: {
				last_config: JSON.stringify({
					config: '[Interface]\nPrivateKey = AAA=\nAddress = 10.8.1.2/32\nJc = 4\nJmin = 40\nJmax = 70\nS1 = 50\nS2 = 60\nH1 = 100\nH2 = 200\nH3 = 300\nH4 = 400\n[Peer]\nPublicKey = BBB=\nEndpoint = 198.51.100.10:51820\n'
				})
			}
		}]
	};
	const jsonBuf = Buffer.from(JSON.stringify(amneziaObj), 'utf8');
	const hdr = Buffer.alloc(4);
	hdr.writeUInt32BE(jsonBuf.length, 0);
	const compressed = Buffer.concat([hdr, zlib.deflateSync(jsonBuf)]);
	const vpnUri = 'vpn://' + compressed.toString('base64').replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
	const decoded = await captured.decodeAmneziaVpnUri(vpnUri);
	assert(decoded.length === 1 && decoded[0].kind === 'ini' && decoded[0].name === 'Amnezia-DE', 'vpn:// AWG decode');

	const mixed = await captured.parseMixedInput(vpnUri);
	assert(mixed.length === 1 && mixed[0].type === 'awg' && mixed[0].host === '198.51.100.10', 'parseMixedInput vpn://');

	// Test per-server queue extraction & sequential RPC calls (prevents LuCI XHR timeout)
	captured.lastData = {
		targets: [
			{ name: 'S1', type: 'reality' },
			{ name: 'S1', type: 'xhttp' },
			{ name: 'HostOnly', type: 'host' },
			{ name: 'S2', type: 'hy2' }
		],
		summary: []
	};
	captured.refreshStats = () => {};
	const names = captured.getProxyServerNames();
	assert(names.length === 2 && names[0] === 'S1' && names[1] === 'S2', 'getProxyServerNames filters host-only and deduplicates');
	execCalls.length = 0;
	captured.runServicesModal('');
	await new Promise((r) => setTimeout(r, 20));
	assert(execCalls.length === 2 && execCalls[0].bin === '/usr/bin/dozor' && execCalls[0].args[1] === 'S1' && execCalls[1].args[1] === 'S2',
		'runServicesModal dispatches per-server check-services calls sequentially');

	console.log('JS unit tests OK (VLESS, XHTTP, HY2, AmneziaVPN vpn:// + AWG INI, sequential RPC)');
}

main().catch((err) => {
	console.error(err);
	process.exit(1);
});
