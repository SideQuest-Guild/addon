// The Herald is a physical prop, not a themed panel. All dimensions below are in UI units.
const metal = ['#341806', '#a86923', '#ffe9a2', '#c38a38', '#774017', '#492107', '#bf8130', '#34170a'];
const silk = ['#300711', '#881126', '#bc2e37', '#761022', '#410710', '#8a1620', '#330410'];
function ramp(id, colors, horizontal = false) {
  return `<linearGradient id="${id}" x2="${horizontal ? 1 : 0}" y2="${horizontal ? 0 : 1}">${colors.map((c, i) =>
    `<stop offset="${i / (colors.length - 1)}" stop-color="${c}"/>`).join('')}</linearGradient>`;
}
const effects = `<filter id="grain"><feTurbulence type="fractalNoise" baseFrequency=".43 .72" numOctaves="3" seed="31"/><feColorMatrix type="saturate" values="0"/></filter>
  <filter id="age"><feTurbulence type="fractalNoise" baseFrequency=".034 .022" numOctaves="5" seed="12"/><feColorMatrix type="saturate" values="0"/></filter>
  <filter id="shadow" x="-25%" y="-35%" width="150%" height="180%"><feGaussianBlur stdDeviation="3.2"/></filter>`;
function art(name, w, h, defs, body, scale = 1) {
  const width = 2 ** Math.round(Math.log2(w * scale));
  const height = 2 ** Math.round(Math.log2(h * scale));
  return { name: 'Herald' + name, w: width, h: height,
    svg: `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 ${w} ${h}" preserveAspectRatio="none"><defs>${effects}${defs}</defs>${body}</svg>` };
}
function repeat(n, draw) { return Array.from({length:n}, (_, i) => draw(i)).join(''); }
function mirrored(width, shape) { return shape + `<g transform="translate(${width} 0) scale(-1 1)">${shape}</g>`; }
const leaf = `<path d="M0 0 Q-3 -8 10 -9 Q8 -3 0 0 M0 0 Q8 0 11 7 Q1 8 0 0"/>`;
const sprig = `<path d="M0 0q18 0 30 -15Q45 -33 57 -22q7 8 -2 12q-6 2 -6 -5q0 -4 4 -3M8 0q24 -1 30 -9q5 -6 9 -1" fill="none" stroke="currentColor"/>
  <g transform="translate(9 -2) rotate(-50)">${leaf}</g><g transform="translate(22 -9) rotate(-55)">${leaf}</g>
  <path d="M29 -15Q23 -25 36 -31Q36 -23 29 -15M39 -23Q46 -35 61 -28Q51 -29 39 -23 M2 0l-4 -3 -4 3 4 3z"/>`;
function paper() {
  // Engraved rules sit inside the ragged outer edge. Keep the reading column clear of stains.
  const side = repeat(270, i => `L${(10 + Math.sin(i*.13)*1.6 + Math.sin(i*37)*.93 + Math.sin(i*.75)*.6).toFixed(2)} ${i*2}`);
  const edge = `M10 0${side}V540H534${side.replace(/L([\d.]+) (\d+)/g, (_, x, y) => `L${544-x} ${540-y}`)}Z`;
  const corner = `<g color="#83411d" fill="currentColor" transform="translate(26 79)">${sprig}</g>`;
  return art('Page', 544, 540, `${ramp('curl',['#713506','#bf8039','#dfb574','#e9c98e','#f3dbab','#f5e0ae','#f7e6b9','#f6e0ae','#f0d39a','#e3be80','#af6a22','#613004'],true)}
    <radialGradient id="vellum"><stop stop-color="#fff4d4"/><stop offset=".76" stop-color="#fff0c8" stop-opacity=".86"/><stop offset="1" stop-color="#fff2c9" stop-opacity="0"/></radialGradient>
    <linearGradient id="shade" x2="0" y2="1"><stop stop-color="#552105" stop-opacity=".76"/><stop offset=".068" stop-color="#9c500d" stop-opacity="0"/><stop offset=".93" stop-color="#9c500d" stop-opacity="0"/><stop offset="1" stop-color="#552105" stop-opacity=".68"/></linearGradient>
    <clipPath id="page"><path d="${edge}"/></clipPath>`,
    `<path d="${edge}" fill="#190a02" filter="url(#shadow)"/><g clip-path="url(#page)">
    <rect width="544" height="540" fill="url(#curl)"/><rect width="544" height="540" fill="url(#vellum)"/>
    <rect width="544" height="540" filter="url(#age)" opacity=".36" style="mix-blend-mode:multiply"/>
    <rect width="544" height="540" filter="url(#grain)" opacity=".22" style="mix-blend-mode:multiply"/>
    ${mirrored(544, `<path d="M23 0V540 M26 0V540" stroke="#7b3916" stroke-width=".8" opacity=".75"/>
      ${repeat(26, i => `<path d="M24.5 ${i*22}l2.8 5 -2.8 5 -2.8 -5z" fill="#743113"/>`)}${corner}`)}
    <path d="M26 79H518M26 477H518" stroke="#73331b" stroke-width="1.5"/><path d="M26 82H518M26 474H518" stroke="#73331b" stroke-width=".8"/>
    ${mirrored(544, `<g transform="translate(46 486) scale(.73 -.73)" color="#7d331f" fill="currentColor">${sprig}</g>`)}
    <rect width="544" height="540" fill="url(#shade)"/></g>`);
}
function roller() {
  const cap = `<g stroke="#331806" stroke-width="1">
    <path fill="url(#wood)" d="M9 23H66V41H9Z"/>
    <path fill="url(#gold)" d="M7 32L18 21H27Q41 32 48 17H60V47H48Q41 32 27 43H18Z"/>
    <path d="M14 30L21 23H25L18 31L25 41H21Z" fill="#612c10"/><path d="M9 32L19 26L15 32L19 38Z" fill="#f7c76f"/>
    ${[[25,23,4],[30,19,3],[40,29,5],[45,42,8],[54,48,5],[60,40,4]].map(([x,h,w])=>`<rect x="${x}" y="${32-h/2}" width="${w}" height="${h}" rx="2" fill="url(#gold)"/><path d="M${x+1} ${33-h/2}v${h-3}" stroke="#fff5be" stroke-opacity=".51"/>`).join('')}
    <rect x="65" y="11" width="14" height="42" rx="2" fill="url(#red)"/>
    <path d="M66 32L72 18L78 32L72 46Z" stroke="#f2ba56" fill="#491210"/><path d="M68 32L72 24L76 32L72 40Z" fill="url(#gold)"/>
    <path d="M80 12V52 M83 12V52 M89 12V52" stroke="#7a4013"/></g>`;
  return art('Roll',640,64, `${ramp('gold',metal)}${ramp('red',silk)}${ramp('wood',['#280d07','#9a4c1a','#552209','#2b0d06'])}
    ${ramp('stock',['#693311','#d8a458','#f9dfaa','#fff1c7','#f7e0af','#eccb8c','#d4ac67','#b57f39','#7b431b','#49210c'])}`,
    `<rect x="14" y="17" width="612" height="40" rx="17" fill="#160706" opacity=".86" filter="url(#shadow)"/>
    <rect x="54" y="10" width="532" height="44" rx="4" fill="url(#stock)" stroke="#482009" stroke-width="1.5"/>
    <svg x="58" y="11" width="524" height="42"><rect width="524" height="42" filter="url(#grain)" opacity=".23" style="mix-blend-mode:multiply"/>
    <rect width="524" height="42" filter="url(#age)" opacity=".42" style="mix-blend-mode:multiply"/></svg>
    <path d="M83 15H557M83 48H557" stroke="#7e4219" opacity=".6"/>${mirrored(640, cap)}`,1.5);
}
function sash() {
  return art('Sash',128,128,`${ramp('silk',silk,true)}${ramp('fold',silk)}`,
    `<path d="M42 20H86V89L114 118L93 115L85 126L64 90L41 126L33 112L13 114L42 78Z" filter="url(#shadow)" opacity=".75"/>
    ${mirrored(128,`<g transform="translate(50 61) rotate(24)"><path d="M-15 0H15V60L0 49L-15 60Z" fill="url(#silk)" stroke="#480816"/><path d="M-12 0V57M12 0V57" stroke="#db9644" stroke-width="1.3"/></g>`)}
    ${[3,47].map(y=>`<g transform="translate(42 ${y})"><rect width="44" height="45" rx="4" fill="url(#fold)"/><path d="M3 1V44M41 1V44" stroke="#efb754" stroke-width="1.4"/></g>`).join('')}`,2);
}
function clasp() {
  return art('Close',32,32,`${ramp('gold',metal)}${ramp('lacquer',silk)}`,
    `<circle cx="16" cy="16" r="15" fill="url(#gold)" stroke="#331408"/><circle cx="16" cy="16" r="12" fill="url(#lacquer)" stroke="#4d2207"/>
    <path d="M11 11L21 21 M11 21L21 11" stroke="#ffecaf" stroke-width="2.3" stroke-linecap="round"/>`,2);
}
// Gold leaf on the raised details of the same stamp the guild uses on raid night.
export function seal(crest, wax) {
  const die = `<image href="${crest}" x="38" y="36" width="52" height="52" filter="url(#leaf)"/>`;
  const gold = `<filter id="leaf" color-interpolation-filters="sRGB"><feColorMatrix type="matrix"
    values=".92 0 0 0 .17   .62 .28 0 0 0   0 .44 0 0 .02   0 0 0 1 0"/></filter>`;
  const bevel = `<circle cx="64" cy="62" r="37" fill="#690a12" stroke="#e67d51" stroke-width=".8"/>
    <circle cx="64" cy="62" r="33" fill="none" stroke="#edac62" stroke-width="2" stroke-dasharray="1.5 4.26"/>
    <path d="M24 49Q31 20 65 19" fill="none" stroke="#fc9370" stroke-width="2" opacity=".68"/>`;
  return art('Seal', 128, 128, gold, wax + bevel + die, 2);
}
export const heraldArt = [paper(), roller(), sash(), clasp()];
