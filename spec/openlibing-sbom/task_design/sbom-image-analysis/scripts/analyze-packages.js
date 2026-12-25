const fs = require('fs');
const path = require('path');
// Sanitized for archive: point this to the local R2 SPDX output dir before running.
const dir = '<R2-spdx-output-dir>';
const images = ['alpine-3.19', 'debian-bookworm-slim', 'python-3.12-slim', 'cann'];

function loadPkgs(file) {
  const raw = fs.readFileSync(file, 'utf-8');
  const j = JSON.parse(raw);
  return { raw, j, pkgs: j.packages || [] };
}
const realPkgs = (pkgs) => pkgs.filter((p) => Array.isArray(p.externalRefs) && p.externalRefs.length > 0);
function purlOf(p) {
  const r = (p.externalRefs || []).find((x) => x.referenceType === 'purl');
  return r ? r.referenceLocator : '';
}
function analyze(raw, j, pkgs) {
  const real = realPkgs(pkgs);
  const byType = {};
  for (const p of real) {
    const m = purlOf(p).match(/^pkg:([^/]+)/);
    const t = m ? m[1] : 'other';
    byType[t] = (byType[t] || 0) + 1;
  }
  const lic = (f) =>
    pkgs.filter((p) => typeof p[f] === 'string' && p[f].trim() && p[f] !== 'NOASSERTION').length;
  return {
    spdxVersion: j.spdxVersion,
    creator: ((j.creationInfo && j.creationInfo.creators) || []).join(','),
    sizeBytes: raw.length,
    total: pkgs.length,
    real: real.length,
    byType,
    purlFilled: real.filter((p) => purlOf(p)).length,
    licenseConcluded: lic('licenseConcluded'),
    licenseDeclared: lic('licenseDeclared')
  };
}
const result = {};
for (const img of images) {
  result[img] = {};
  for (const tool of ['trivy', 'syft']) {
    const f = path.join(dir, `${img}-r2-${tool}.spdx.json`);
    if (!fs.existsSync(f)) { result[img][tool] = 'missing'; continue; }
    const { raw, j, pkgs } = loadPkgs(f);
    result[img][tool] = analyze(raw, j, pkgs);
  }
  const fT = path.join(dir, `${img}-r2-trivy.spdx.json`);
  const fS = path.join(dir, `${img}-r2-syft.spdx.json`);
  if (fs.existsSync(fT) && fs.existsSync(fS)) {
    const key = (p) => `${p.name}@${p.versionInfo}`;
    const tset = new Set(realPkgs(loadPkgs(fT).pkgs).map(key));
    const sset = new Set(realPkgs(loadPkgs(fS).pkgs).map(key));
    let both = 0;
    for (const k of tset) if (sset.has(k)) both++;
    result[img].overlap = { both, trivyOnly: tset.size - both, syftOnly: sset.size - both };
  }
}
console.log(JSON.stringify(result, null, 1));
