let uid = 0;

function svgWrap(body: string): string {
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" aria-hidden="true">${body}</svg>`;
}

type GradStop = readonly [string, string, (number | string)?];
function linearGrad(
  id: string,
  x1: number,
  y1: number,
  x2: number,
  y2: number,
  stops: readonly GradStop[],
): string {
  const s = stops
    .map(([offset, color, opacity]) =>
      opacity !== undefined
        ? `<stop offset="${offset}" stop-color="${color}" stop-opacity="${opacity}"/>`
        : `<stop offset="${offset}" stop-color="${color}"/>`,
    )
    .join('');
  return `<linearGradient id="${id}" x1="${x1}" y1="${y1}" x2="${x2}" y2="${y2}" gradientUnits="userSpaceOnUse">${s}</linearGradient>`;
}

function isoBox(
  x: number,
  y: number,
  sx: number,
  sy: number,
  h: number,
  topFill: string,
  leftFill: string,
  rightFill: string,
  stroke = '',
): string {
  const fx = x;
  const fy = y;
  const lx = x - sx;
  const ly = y - sx * 0.5;
  const rx = x + sy;
  const ry = y - sy * 0.5;
  const bx = x - sx + sy;
  const by = y - (sx + sy) * 0.5;

  const sAttr = stroke ? ` stroke="${stroke}" stroke-linejoin="round"` : '';
  return [
    `<polygon points="${bx},${by - h} ${rx},${ry - h} ${fx},${fy - h} ${lx},${ly - h}" fill="${topFill}"${sAttr}/>`,
    `<polygon points="${lx},${ly - h} ${fx},${fy - h} ${fx},${fy} ${lx},${ly}" fill="${leftFill}"${sAttr}/>`,
    `<polygon points="${fx},${fy - h} ${rx},${ry - h} ${rx},${ry} ${fx},${fy}" fill="${rightFill}"${sAttr}/>`,
  ].join('');
}

function glintStar(cx: number, cy: number, r: number, fill = '#ffffff'): string {
  const ir = r * 0.28;
  return `<path d="M${cx},${cy - r} Q${cx + ir},${cy - ir} ${cx + r},${cy} Q${cx + ir},${cy + ir} ${cx},${cy + r} Q${cx - ir},${cy + ir} ${cx - r},${cy} Q${cx - ir},${cy - ir} ${cx},${cy - r}Z" fill="${fill}"/>`;
}

function isoWindows(
  x: number,
  y: number,
  cols: number,
  rows: number,
  dx: number,
  dy: number,
  w: number,
  h: number,
  gapX: number,
  gapY: number,
  fill: string,
): string {
  let out = '';
  for (let r = 0; r < rows; r++) {
    for (let c = 0; c < cols; c++) {
      const ox = x + c * (w + gapX) * dx;
      const oy = y + c * (w + gapX) * dy + r * (h + gapY);
      const x2 = ox + w * dx;
      const y2 = oy + w * dy;
      out += `<polygon points="${ox},${oy} ${x2},${y2} ${x2},${y2 + h} ${ox},${oy + h}" fill="${fill}"/>`;
    }
  }
  return out;
}

function toyTree(cx: number, cy: number, scale = 1, palette = 'emerald') {
  const colors =
    palette === 'lime'
      ? { dark: '#3ba323', mid: '#78e334', light: '#b5f74a' }
      : { dark: '#1a7a29', mid: '#32b838', light: '#73ed45' };
  const s = scale;
  return [
    `<ellipse cx="${cx}" cy="${cy + 1 * s}" rx="${6.2 * s}" ry="${3.2 * s}" fill="#175923" opacity="0.55"/>`,
    `<path d="M${cx - 1.6 * s},${cy + 0.5 * s} L${cx - 1.2 * s},${cy - 6.5 * s} L${cx + 1.2 * s},${cy - 6.5 * s} L${cx + 1.6 * s},${cy + 0.5 * s} Z" fill="#824922"/>`,
    `<circle cx="${cx + 1.2 * s}" cy="${cy - 8.2 * s}" r="${5.2 * s}" fill="${colors.dark}"/>`,
    `<circle cx="${cx - 1.5 * s}" cy="${cy - 9.2 * s}" r="${5.4 * s}" fill="${colors.mid}"/>`,
    `<circle cx="${cx}" cy="${cy - 12.2 * s}" r="${4.6 * s}" fill="${colors.mid}"/>`,
    `<ellipse cx="${cx - 1.4 * s}" cy="${cy - 13.6 * s}" rx="${2.6 * s}" ry="${1.8 * s}" fill="${colors.light}"/>`,
  ].join('');
}

function renderRoad(p: string): string {
  const defs = [
    linearGrad(`${p}grass`, 10, 12, 54, 50, [
      ['0%', '#62e349'],
      ['100%', '#289e35'],
    ]),
    linearGrad(`${p}asphalt`, 32, 11, 32, 48, [
      ['0%', '#49566e'],
      ['100%', '#283242'],
    ]),
  ].join('');

  return svgWrap(`
    <defs>${defs}</defs>
    <!-- Chunky 3D diorama grass plinth -->
    <polygon points="6,47 58,47 58,53 6,53" fill="#186e28"/>
    <polygon points="15,11 49,11 58,47 6,47" fill="url(#${p}grass)" stroke="#7af056" stroke-width="1.2" stroke-linejoin="round"/>
    <line x1="6.5" y1="47" x2="57.5" y2="47" stroke="#96ff6e" stroke-width="1.6" stroke-linecap="round"/>

    <!-- Cute grass verge tufts -->
    <path d="M10,36 Q12,30 14,35 Q16,29 17,36 Z" fill="#82f250"/>
    <path d="M47,26 Q49,21 51,25 Q53,20 54,26 Z" fill="#82f250"/>

    <!-- Asphalt road bed + 3D front curb cut -->
    <polygon points="15.5,47 48.5,47 48.5,53 15.5,53" fill="#1d2430"/>
    <polygon points="27,11 37,11 48.5,47 15.5,47" fill="url(#${p}asphalt)"/>

    <!-- Bright white perspective edging -->
    <polygon points="26.5,11 28.2,11 19,47 15.5,47" fill="#ffffff"/>
    <polygon points="35.8,11 37.5,11 48.5,47 45,47" fill="#ffffff"/>
    <polygon points="15.5,47 19,47 19,53 15.5,53" fill="#cfdceb"/>
    <polygon points="45,47 48.5,47 48.5,53 45,53" fill="#cfdceb"/>

    <!-- Double dashed yellow center stripe in perspective -->
    <g fill="#ffd61f">
      <!-- Dash 1 (horizon) -->
      <polygon points="31.0,12.5 31.7,12.5 31.4,16.5 30.5,16.5"/>
      <polygon points="32.3,12.5 33.0,12.5 33.5,16.5 32.6,16.5"/>
      <!-- Dash 2 (mid) -->
      <polygon points="30.2,20 31.2,20 30.7,28 29.3,28"/>
      <polygon points="32.8,20 33.8,20 34.7,28 33.3,28"/>
      <!-- Dash 3 (foreground) -->
      <polygon points="28.8,33 30.4,33 29.6,45 27.4,45"/>
      <polygon points="33.6,33 35.2,33 36.6,45 34.4,45"/>
    </g>

    <!-- Subtle asphalt sheen -->
    <polygon points="29,11 35,11 42,47 22,47" fill="#ffffff" opacity="0.06"/>
  `);
}

function renderResidential(p: string): string {
  const defs = [
    linearGrad(`${p}roof`, 20, 14, 42, 36, [
      ['0%', '#6ef046'],
      ['100%', '#28a332'],
    ]),
    linearGrad(`${p}grass`, 10, 32, 54, 56, [
      ['0%', '#64e346'],
      ['100%', '#2da835'],
    ]),
  ].join('');

  return svgWrap(`
    <defs>${defs}</defs>
    <!-- Grassy diorama pad -->
    ${isoBox(32, 57, 24, 24, 4.5, `url(#${p}grass)`, '#248c2d', '#176622', '#176622')}
    <polyline points="8.5,40.5 32,52.5 55.5,40.5" fill="none" stroke="#92ff66" stroke-width="1.3" stroke-linecap="round"/>

    <!-- Cream cottage walls -->
    ${isoBox(36, 49, 16, 13, 13, '#fff7e3', '#fff4db', '#e8cfa9')}

    <!-- Right-side gable triangle (shaded cream) -->
    <polygon points="36,36 49,29.5 42.5,21.5" fill="#e8cfa9"/>

    <!-- Back-right overhang & shadow under eaves -->
    <polygon points="36,36 49,29.5 49,31.5 36,38" fill="#c9ae88"/>
    <polygon points="20,28 36,36 36,38 20,30" fill="#d9be98"/>

    <!-- Chimney -->
    ${isoBox(34, 20, 3.2, 3.2, 7.5, '#f2876b', '#e65535', '#b8351c')}
    <ellipse cx="34" cy="11.5" rx="2.6" ry="1.2" fill="#fff6e0"/>
    <!-- Smoke puffs -->
    <circle cx="35.5" cy="8.5" r="2.1" fill="#ffffff" opacity="0.9"/>
    <circle cx="38.2" cy="6.2" r="2.6" fill="#eef6ff" opacity="0.8"/>

    <!-- Saturated leaf green gable roof (broad lit front-left slope) -->
    <polygon points="18.5,28.5 36,37.2 43,21.2 25.5,12.5" fill="url(#${p}roof)" stroke="#1e7d26" stroke-width="0.9" stroke-linejoin="round"/>
    <!-- Right roof bargeboard trim -->
    <polygon points="36,37.2 42.5,21.5 49.8,30.2 48.6,30.8 42.4,23.2 37,36.7" fill="#218529"/>
    <!-- Bright ridge highlight -->
    <line x1="25.8" y1="12.8" x2="42.8" y2="21.3" stroke="#9eff6e" stroke-width="1.8" stroke-linecap="round"/>
    <!-- Subtle shingle accent -->
    <line x1="23" y1="20" x2="39" y2="28" stroke="#8cf55b" stroke-width="1.1" stroke-linecap="round" opacity="0.65"/>

    <!-- Friendly front door & steps -->
    <polygon points="29.5,38.5 33.5,40.5 33.5,47.8 29.5,45.8" fill="#b85d27"/>
    <polygon points="30.2,39.3 32.8,40.6 32.8,46.8 30.2,45.5" fill="#d97836"/>
    <circle cx="32.2" cy="43.8" r="0.65" fill="#ffe159"/>

    <!-- Warm glowing paned windows -->
    <polygon points="22.5,34.5 27,36.8 27,41.8 22.5,39.5" fill="#ffd954" stroke="#b57a3c" stroke-width="0.8"/>
    <line x1="24.75" y1="35.65" x2="24.75" y2="40.65" stroke="#fff9d6" stroke-width="0.7"/>
    <polygon points="40.5,34.8 45,32.5 45,37.5 40.5,39.8" fill="#78d9ff" stroke="#91a8bf" stroke-width="0.8"/>
    <polygon points="41.2,35.2 43,34.3 41.2,38.5" fill="#ffffff" opacity="0.65"/>
    <!-- Little gable attic window -->
    <circle cx="42.5" cy="27.8" r="1.8" fill="#ffe169" stroke="#b57a3c" stroke-width="0.7"/>

    <!-- Charming toy tree beside cottage -->
    ${toyTree(14.5, 42, 0.95, 'emerald')}
  `);
}

function renderCommercial(p: string): string {
  const defs = [
    linearGrad(`${p}bLeft1`, 17, 10, 28, 46, [
      ['0%', '#40b3ff'],
      ['100%', '#1560d4'],
    ]),
    linearGrad(`${p}bRight1`, 28, 10, 38, 46, [
      ['0%', '#1854bd'],
      ['100%', '#0c2c73'],
    ]),
    linearGrad(`${p}bLeft2`, 31, 24, 41, 50, [
      ['0%', '#4ec2ff'],
      ['100%', '#1a6ee0'],
    ]),
    linearGrad(`${p}bRight2`, 41, 24, 51, 50, [
      ['0%', '#1a58c2'],
      ['100%', '#0e327a'],
    ]),
  ].join('');

  return svgWrap(`
    <defs>${defs}</defs>
    <!-- Sleek plaza base -->
    ${isoBox(32, 57, 23, 23, 4, '#7999bd', '#4f6d8f', '#344c6b')}
    <polyline points="9.5,41.5 32,53 54.5,41.5" fill="none" stroke="#9ec4eb" stroke-width="1.2" stroke-linecap="round"/>

    <!-- Back-Left Tall Office Tower -->
    ${isoBox(28, 46, 11, 10, 30, '#a6ecff', `url(#${p}bLeft1)`, `url(#${p}bRight1)`)}
    <!-- Recessed rooftop & parapet -->
    <polygon points="27,7.5 35.8,11.9 28,15.8 19.2,11.4" fill="#3273b8"/>
    ${isoBox(28, 12.5, 4.5, 4, 2.5, '#e8f8ff', '#9cd7ff', '#62a4e0')}
    <!-- Rooftop spire -->
    <line x1="27.5" y1="9" x2="27.5" y2="2.5" stroke="#dff7ff" stroke-width="1.6" stroke-linecap="round"/>
    ${glintStar(27.5, 2.5, 2.4, '#b8f7ff')}

    <!-- Horizontal cyan glass floor bands (Tower 1) -->
    ${isoWindows(18.5, 14.5, 3, 6, 1, 0.5, 2.3, 2.6, 0.9, 1.8, '#73edff')}
    ${isoWindows(29.8, 17.5, 2, 6, 1, -0.5, 3.1, 2.6, 1.1, 1.8, '#2cb3eb')}

    <!-- Bright cyan diagonal glass reflections (Tower 1) -->
    <polygon points="17,18 28,23.5 28,29 17,23.5" fill="#c7fbff" opacity="0.48"/>
    <polygon points="17,31 28,36.5 28,39.5 17,34" fill="#8cf4ff" opacity="0.35"/>

    <!-- Front-Right Companion Office Tower -->
    ${isoBox(41, 50, 10, 10, 21, '#b5f0ff', `url(#${p}bLeft2)`, `url(#${p}bRight2)`)}
    <!-- Rooftop detail (recessed deck + skylight/helipad pad) -->
    <polygon points="41,20.5 48.8,24.4 41,28.3 33.2,24.4" fill="#397cc4"/>
    <ellipse cx="41" cy="24.4" rx="4.2" ry="2.1" fill="#7be8ff" opacity="0.85"/>
    <ellipse cx="41" cy="24.4" rx="2.3" ry="1.15" fill="#ffffff" opacity="0.7"/>

    <!-- Windows & cyan reflections (Tower 2) -->
    ${isoWindows(32.5, 27.5, 3, 4, 1, 0.5, 2.1, 2.6, 0.8, 1.8, '#8af2ff')}
    ${isoWindows(42.8, 30.2, 2, 4, 1, -0.5, 3.1, 2.6, 1.1, 1.8, '#36bdf0')}
    <polygon points="31,32 41,37 41,41.5 31,36.5" fill="#d4fcff" opacity="0.5"/>
    <polygon points="41,35 51,30 51,33.5 41,38.5" fill="#7deeff" opacity="0.28"/>

    <!-- Entrance canopy glint -->
    ${glintStar(41, 29, 2.6, '#ffffff')}
  `);
}

function renderIndustrial(p: string): string {
  const defs = [
    linearGrad(`${p}yLeft`, 16, 27, 34, 50, [
      ['0%', '#ffd72e'],
      ['100%', '#f2a10c'],
    ]),
    linearGrad(`${p}yRight`, 34, 36, 49, 43, [
      ['0%', '#db8809'],
      ['100%', '#b56304'],
    ]),
    linearGrad(`${p}stack`, 0, 0, 1, 0, [
      ['0%', '#ff623b'],
      ['100%', '#bd270d'],
    ]),
  ].join('');

  return svgWrap(`
    <defs>${defs}</defs>
    <!-- Concrete factory slab -->
    ${isoBox(32, 57, 23, 23, 4, '#889ab0', '#5b6c82', '#3c4b5e')}
    <polyline points="9.5,41.5 32,53 54.5,41.5" fill="none" stroke="#b0c2d6" stroke-width="1.2" stroke-linecap="round"/>

    <!-- Back smokestacks (orange-red and white stripes) -->
    <!-- Stack 1 (tall) -->
    <g>
      <path d="M23.5,24 L24.2,8 L29.8,8 L30.5,24 Z" fill="#ffffff"/>
      <path d="M24.2,8 L29.8,8 L30.0,12 L24.0,12 Z" fill="#ff4724"/>
      <path d="M23.8,16 L30.2,16 L30.4,20.5 L23.6,20.5 Z" fill="#ff4724"/>
      <path d="M27,8 L29.8,8 L30.5,24 L27,24 Z" fill="#000000" opacity="0.18"/>
      <ellipse cx="27" cy="8" rx="2.9" ry="1.1" fill="#3a4554"/>
    </g>
    <!-- Stack 2 (medium) -->
    <g>
      <path d="M32.5,22 L33.1,10.5 L37.9,10.5 L38.5,22 Z" fill="#ffffff"/>
      <path d="M33.1,10.5 L37.9,10.5 L38.1,14 L32.9,14 Z" fill="#ff4724"/>
      <path d="M32.8,17.5 L38.2,17.5 L38.4,21 L32.6,21 Z" fill="#ff4724"/>
      <path d="M35.5,10.5 L37.9,10.5 L38.5,22 L35.5,22 Z" fill="#000000" opacity="0.18"/>
      <ellipse cx="35.5" cy="10.5" rx="2.4" ry="0.95" fill="#3a4554"/>
    </g>

    <!-- Cute puffy steam clouds -->
    <circle cx="28.5" cy="5.2" r="2.5" fill="#ffffff" opacity="0.92"/>
    <circle cx="32.2" cy="4.2" r="2.9" fill="#eaf3ff" opacity="0.88"/>
    <circle cx="36.2" cy="5.0" r="2.2" fill="#dcebff" opacity="0.8"/>
    <circle cx="37.2" cy="7.6" r="2.0" fill="#ffffff" opacity="0.88"/>

    <!-- Factory body -->
    ${isoBox(34, 50, 18, 15, 14, '#ffe552', `url(#${p}yLeft)`, `url(#${p}yRight)`)}

    <!-- Bright golden yellow sawtooth roof (3 matching sawtooth bays) -->
    <!-- Tooth 3 (back) -->
    <polygon points="16,21 22,30 37,22.5 31,13.5" fill="#ffeb59"/>
    <polygon points="22,30 22,24 37,16.5 37,22.5" fill="#4ec2ff"/>
    <!-- Tooth 2 (mid) -->
    <polygon points="22,24 28,33 43,25.5 37,16.5" fill="#ffe645"/>
    <polygon points="28,33 28,27 43,19.5 43,25.5" fill="#4ec2ff"/>
    <!-- Tooth 1 (front) -->
    <polygon points="28,27 34,36 49,28.5 43,19.5" fill="#ffdf33"/>
    <!-- Sawtooth right gable profiles (golden shadow) -->
    <polygon points="31,13.5 37,22.5 37,16.5" fill="#d98908"/>
    <polygon points="37,16.5 43,25.5 43,19.5" fill="#d98908"/>
    <polygon points="43,19.5 49,28.5 34,36" fill="#d98908"/>
    <!-- Skylight glass glints -->
    <line x1="23.5" y1="26" x2="35.5" y2="20" stroke="#c7f5ff" stroke-width="1.3" stroke-linecap="round"/>
    <line x1="29.5" y1="29" x2="41.5" y2="23" stroke="#c7f5ff" stroke-width="1.3" stroke-linecap="round"/>
    <!-- Bright yellow ridge highlights -->
    <line x1="16" y1="21" x2="31" y2="13.5" stroke="#fff9a6" stroke-width="1.2" stroke-linecap="round"/>
    <line x1="22" y1="24" x2="37" y2="16.5" stroke="#fff9a6" stroke-width="1.2" stroke-linecap="round"/>
    <line x1="28" y1="27" x2="43" y2="19.5" stroke="#fff89e" stroke-width="1.2" stroke-linecap="round"/>

    <!-- Factory loading bay & hazard accent -->
    <polygon points="19.5,36 27.5,40 27.5,46.8 19.5,42.8" fill="#3a4a5e"/>
    <line x1="20.5" y1="38.2" x2="26.5" y2="41.2" stroke="#7d92ab" stroke-width="1.1"/>
    <line x1="20.5" y1="40.5" x2="26.5" y2="43.5" stroke="#7d92ab" stroke-width="1.1"/>
    <polygon points="39,38 45,35 45,38.5 39,41.5" fill="#6be0ff"/>
  `);
}

function renderParks(p: string): string {
  const defs = [
    linearGrad(`${p}grass`, 8, 30, 56, 54, [
      ['0%', '#7bf249'],
      ['100%', '#2aa835'],
    ]),
  ].join('');

  return svgWrap(`
    <defs>${defs}</defs>
    <!-- Chunky organic grass island tuft -->
    <path d="M9,41 C9,35 20,28 32,28 C44,28 55,35 55,41 L55,46 C55,51 44,56 32,56 C20,56 9,51 9,46 Z" fill="#176924"/>
    <path d="M9,40 C9,34 20,27 32,27 C44,27 55,34 55,40 C55,46 44,52 32,52 C20,52 9,46 9,40 Z" fill="url(#${p}grass)" stroke="#92ff66" stroke-width="1.2"/>

    <!-- Sculpted grass blades / tufts -->
    <path d="M13,43 L11.5,37 L15,41 L16.5,36 L17.5,42 Z" fill="#8df752"/>
    <path d="M47,44 L48.5,38 L50.5,42 L52.5,37 L51.5,44 Z" fill="#6ee344"/>

    <!-- Two leafy lime & green trees -->
    ${toyTree(22.5, 36.5, 1.15, 'lime')}
    ${toyTree(40.5, 35, 1.05, 'emerald')}

    <!-- Cute miniature park bench in foreground -->
    <g>
      <!-- Bench shadow -->
      <ellipse cx="32" cy="46.5" rx="7.5" ry="2.2" fill="#196b26" opacity="0.45"/>
      <!-- Iron legs -->
      <line x1="27" y1="43" x2="27" y2="46.8" stroke="#2d3b4e" stroke-width="1.8" stroke-linecap="round"/>
      <line x1="36.5" y1="43" x2="36.5" y2="46.8" stroke="#2d3b4e" stroke-width="1.8" stroke-linecap="round"/>
      <!-- Seat & backrest slats -->
      <polygon points="25.5,42.2 38,42.2 39,44.4 26.5,44.4" fill="#f5a647"/>
      <polygon points="25.5,38.8 37.5,38.8 37.8,41.6 25.8,41.6" fill="#d47b26"/>
      <line x1="26" y1="39.8" x2="37.2" y2="39.8" stroke="#ffcf78" stroke-width="1.1"/>
    </g>

    <!-- Tiny bright flower accents -->
    <circle cx="19" cy="45" r="1.4" fill="#ffe14d"/>
    <circle cx="44" cy="43.5" r="1.4" fill="#ff7aa2"/>
  `);
}

function renderUtilities(p: string): string {
  const defs = [
    linearGrad(`${p}bolt`, 20, 8, 44, 54, [
      ['0%', '#fff35c'],
      ['55%', '#ffd014'],
      ['100%', '#ffa200'],
    ]),
    linearGrad(`${p}bevel`, 20, 12, 52, 58, [
      ['0%', '#ff8c1a'],
      ['100%', '#cc3f00'],
    ]),
  ].join('');

  return svgWrap(`
    <defs>${defs}</defs>
    <!-- Orange 3D beveled side extrusion (clean quads, offset +5, +4) -->
    <polygon points="45,8 50,12 40,30 35,26" fill="#e65600" stroke="#b33400" stroke-width="0.6" stroke-linejoin="round"/>
    <polygon points="35,26 49,26 54,30 40,30" fill="#ff7d1a"/>
    <polygon points="49,26 54,30 25,60 20,56" fill="url(#${p}bevel)" stroke="#b33400" stroke-width="0.6" stroke-linejoin="round"/>
    <polygon points="15,34 29,34 34,38 20,38" fill="#eb5d00" stroke="#b33400" stroke-width="0.6" stroke-linejoin="round"/>

    <!-- Bold gold front face -->
    <polygon points="30,8 45,8 35,26 49,26 20,56 29,34 15,34" fill="url(#${p}bolt)" stroke="#fff799" stroke-width="1.2" stroke-linejoin="round"/>

    <!-- Glossy inner glint facet -->
    <polygon points="31.5,10 38,10 27.5,31.5 18.5,31.5" fill="#ffffff" opacity="0.45"/>

    <!-- Electric sparkle glints -->
    ${glintStar(49, 14, 3.4, '#fff799')}
    ${glintStar(14, 47, 2.5, '#ffe55c')}
  `);
}

function renderServices(p: string): string {
  const defs = [
    linearGrad(`${p}wLeft`, 15, 23, 33, 50, [
      ['0%', '#ffffff'],
      ['100%', '#dce8f7'],
    ]),
    linearGrad(`${p}wRight`, 33, 24, 49, 50, [
      ['0%', '#cfdef0'],
      ['100%', '#a5bddb'],
    ]),
  ].join('');

  return svgWrap(`
    <defs>${defs}</defs>
    <!-- Civic plaza base -->
    ${isoBox(32, 57, 23, 23, 4, '#79d66b', '#30a63b', '#1d782b')}
    <polyline points="9.5,41.5 32,53 54.5,41.5" fill="none" stroke="#a6ff8c" stroke-width="1.2" stroke-linecap="round"/>

    <!-- Main hospital building -->
    ${isoBox(33, 50, 18, 16, 18, '#ffffff', `url(#${p}wLeft)`, `url(#${p}wRight)`)}

    <!-- Rooftop recessed pad & parapet -->
    <polygon points="31,16.5 46.5,24.2 33,31 17.5,23.2" fill="#d9e7f7"/>

    <!-- Blue trim & hospital window strips -->
    ${isoWindows(17.5, 28, 3, 2, 1, 0.5, 3.4, 3.4, 1.3, 2.2, '#40b3ff')}
    ${isoWindows(36, 33.5, 3, 2, 1, -0.5, 3.2, 3.4, 1.1, 2.2, '#2491eb')}

    <!-- Teal-blue entrance awning & glass doors -->
    <polygon points="21,41 28,44.5 28,47.5 21,44" fill="#1b7fc2"/>
    <polygon points="19.5,39.8 29,44.5 31.5,43.2 22,38.5" fill="#32c5ff"/>
    <polygon points="19.5,39.8 29,44.5 29,46 19.5,41.3" fill="#128fd6"/>

    <!-- Bold 3D Red Cross on roof -->
    <g>
      <!-- Helipad circle -->
      <ellipse cx="32" cy="24" rx="8.5" ry="4.4" fill="#ffffff" stroke="#8cb6e8" stroke-width="1"/>
      <!-- 3D shadow depth of cross -->
      <path d="M29.2,20.5 L34.8,20.5 L34.8,23 L38.5,23 L38.5,26.2 L34.8,26.2 L34.8,28.8 L29.2,28.8 L29.2,26.2 L25.5,26.2 L25.5,23 L29.2,23 Z" fill="#a80d1e"/>
      <!-- Crisp bright red cross top -->
      <path d="M29.2,18.8 L34.8,18.8 L34.8,21.3 L38.5,21.3 L38.5,24.5 L34.8,24.5 L34.8,27.1 L29.2,27.1 L29.2,24.5 L25.5,24.5 L25.5,21.3 L29.2,21.3 Z" fill="#ff3347" stroke="#ff7a87" stroke-width="0.6" stroke-linejoin="round"/>
    </g>

    <!-- Corner glint -->
    ${glintStar(45, 19, 2.5, '#ffffff')}
  `);
}

function renderBulldoze(p: string): string {
  const defs = [
    linearGrad(`${p}cab`, 24, 15, 48, 36, [
      ['0%', '#ffea54'],
      ['100%', '#f2a400'],
    ]),
    linearGrad(`${p}blade`, 8, 34, 24, 52, [
      ['0%', '#ffe042'],
      ['100%', '#e89600'],
    ]),
  ].join('');

  return svgWrap(`
    <defs>${defs}</defs>
    <!-- Far caterpillar track peeking behind -->
    <path d="M36,29 L52,37 C55,38.5 55,44 51,45 L35,37 Z" fill="#2b374a" stroke="#627694" stroke-width="1"/>

    <!-- Yellow chassis & engine hood -->
    ${isoBox(32, 43, 14, 12, 8, '#ffe042', '#f7b200', '#cf7f00')}
    <!-- Engine grille stripes -->
    <line x1="20" y1="33.5" x2="20" y2="37.5" stroke="#8c5300" stroke-width="1.3" stroke-linecap="round"/>
    <line x1="23" y1="35" x2="23" y2="39" stroke="#8c5300" stroke-width="1.3" stroke-linecap="round"/>
    <!-- Exhaust pipe on engine hood -->
    <rect x="24.5" y="23.5" width="2.4" height="6" rx="1" fill="#4f6078"/>
    <ellipse cx="25.7" cy="23.5" rx="1.5" ry="0.65" fill="#b4c6db"/>

    <!-- Chunky yellow cab -->
    ${isoBox(40, 35, 10, 10, 12, '#fff06e', `url(#${p}cab)`, '#cf7f00')}
    <!-- Cab glass windows with cyan reflection -->
    <polygon points="31.8,21.2 38.5,24.5 38.5,31.2 31.8,27.8" fill="#5cd6ff"/>
    <polygon points="32.3,21.8 35.5,23.4 33,28.4 32.3,28" fill="#d9fbff" opacity="0.65"/>
    <polygon points="41.5,24.5 48.2,21.2 48.2,27.8 41.5,31.2" fill="#2ea8e6"/>
    <!-- Orange roof beacon -->
    <ellipse cx="40" cy="18.2" rx="2.4" ry="1.4" fill="#ff5917"/>
    <ellipse cx="39.5" cy="17.6" rx="1.1" ry="0.6" fill="#ffcf70"/>

    <!-- Near caterpillar track (bright rim + steel wheels so it pops on #19253b) -->
    <g>
      <path d="M23,36.5 L42,46 C45.5,47.8 45.5,54.5 41,54.5 C39.5,54.5 38,54 36.5,53.2 L19.5,44.8 C16,43 16.5,36.5 20.5,36.2 C21.4,36.1 22.2,36.2 23,36.5 Z" fill="#2a3647" stroke="#859bb8" stroke-width="1.4"/>
      <path d="M22,39 L40,48 C42,49 41.5,52 39,51.2 L21,42.2 C19,41.2 19.5,38.2 22,39 Z" fill="#18212e"/>
      <!-- Steel drive wheels -->
      <circle cx="22.5" cy="41.5" r="2.6" fill="#d6e2f0" stroke="#788ca6" stroke-width="0.9"/>
      <circle cx="31" cy="45.8" r="2.6" fill="#d6e2f0" stroke="#788ca6" stroke-width="0.9"/>
      <circle cx="39.5" cy="50" r="2.6" fill="#d6e2f0" stroke="#788ca6" stroke-width="0.9"/>
    </g>

    <!-- Heavy hydraulic lift arm -->
    <polygon points="18,41 28,42.5 28,45.5 18,44" fill="#e69400"/>

    <!-- Chunky curved front blade with gleaming steel edge -->
    <g>
      <path d="M7.5,39.5 C7.5,36.5 9.5,34 12,33.5 L26.5,40.8 C24.2,42 23,45 23,49 L23,52.8 L7.5,45 Z" fill="url(#${p}blade)" stroke="#fff380" stroke-width="1" stroke-linejoin="round"/>
      <!-- Steel cutting edge at bottom -->
      <polygon points="7.5,43.5 23,51.2 23,53.8 7.5,46" fill="#eef6ff"/>
      <polygon points="23,51.2 26,49.5 26,52.1 23,53.8" fill="#9eb3cc"/>
      <!-- Blade ribs -->
      <line x1="12" y1="35.5" x2="12" y2="45" stroke="#cc7b00" stroke-width="1.3" stroke-linecap="round"/>
      <line x1="18.5" y1="38.8" x2="18.5" y2="48.5" stroke="#cc7b00" stroke-width="1.3" stroke-linecap="round"/>
    </g>
    ${glintStar(11, 35, 2.2, '#ffffff')}
  `);
}

function renderLogo(p: string): string {
  const defs = [
    linearGrad(`${p}grass`, 10, 32, 54, 54, [
      ['0%', '#75f048'],
      ['100%', '#2aa835'],
    ]),
    linearGrad(`${p}turqL`, 23, 14, 32, 42, [
      ['0%', '#3bf5dc'],
      ['100%', '#10b0a6'],
    ]),
    linearGrad(`${p}turqR`, 32, 14, 41, 42, [
      ['0%', '#0f8c8c'],
      ['100%', '#085961'],
    ]),
    linearGrad(`${p}blueL`, 14, 22, 21, 44, [
      ['0%', '#42b8ff'],
      ['100%', '#196be0'],
    ]),
    linearGrad(`${p}blueR`, 21, 22, 28, 44, [
      ['0%', '#1854bd'],
      ['100%', '#0d3178'],
    ]),
    linearGrad(`${p}yelL`, 36, 26, 43, 44, [
      ['0%', '#ffea54'],
      ['100%', '#f5a600'],
    ]),
    linearGrad(`${p}yelR`, 43, 26, 50, 44, [
      ['0%', '#d98400'],
      ['100%', '#a85900'],
    ]),
  ].join('');

  return svgWrap(`
    <defs>${defs}</defs>
    <!-- Grassy base island -->
    ${isoBox(32, 57, 24, 24, 4.5, `url(#${p}grass)`, '#248c2d', '#176622', '#176622')}
    <polyline points="8.5,40.5 32,52.5 55.5,40.5" fill="none" stroke="#9eff6e" stroke-width="1.4" stroke-linecap="round"/>

    <!-- Back-Center Tall Turquoise Skyscraper -->
    ${isoBox(32, 42, 9, 9, 23, '#9effef', `url(#${p}turqL)`, `url(#${p}turqR)`)}
    ${isoBox(32, 17, 5, 5, 3.5, '#c7fff7', '#3bf5dc', '#0e8b8c')}
    <!-- Skyscraper spire & glint -->
    <line x1="32" y1="11" x2="32" y2="4.5" stroke="#dcfff9" stroke-width="1.6" stroke-linecap="round"/>
    ${glintStar(32, 4.5, 2.7, '#ffffff')}
    <!-- Turquoise sky-highlight window bands -->
    ${isoWindows(24.3, 18, 2, 5, 1, 0.5, 2.6, 2.4, 1, 1.8, '#b8fff3')}
    ${isoWindows(33.5, 20.5, 2, 5, 1, -0.5, 2.6, 2.4, 1, 1.8, '#54d9cf')}
    <polygon points="23,20 32,24.5 32,28 23,23.5" fill="#ffffff" opacity="0.32"/>

    <!-- Left Saturated Blue Skyscraper -->
    ${isoBox(21, 44, 7.5, 7.5, 18, '#96deff', `url(#${p}blueL)`, `url(#${p}blueR)`)}
    <polyline points="13.8,22.2 21,25.8 28.2,22.2" fill="none" stroke="#d4f3ff" stroke-width="1" stroke-linecap="round"/>
    ${isoWindows(14.8, 25.2, 2, 4, 1, 0.5, 2.2, 2.3, 0.9, 1.7, '#99ecff')}
    ${isoWindows(22.2, 27.6, 2, 4, 1, -0.5, 2.2, 2.3, 0.9, 1.7, '#3ab7eb')}
    <polygon points="13.5,27 21,30.8 21,34 13.5,30.2" fill="#d6fbff" opacity="0.38"/>

    <!-- Right Saturated Yellow Skyscraper -->
    ${isoBox(43, 44, 7.5, 7.5, 15, '#fff696', `url(#${p}yelL)`, `url(#${p}yelR)`)}
    <polyline points="35.8,25.2 43,28.8 50.2,25.2" fill="none" stroke="#fffbd1" stroke-width="1" stroke-linecap="round"/>
    ${isoWindows(36.8, 28.2, 2, 3, 1, 0.5, 2.2, 2.3, 0.9, 1.7, '#fff7b8')}
    ${isoWindows(44.2, 30.6, 2, 3, 1, -0.5, 2.2, 2.3, 0.9, 1.7, '#ffd24d')}
    <polygon points="35.5,30 43,33.8 43,36.8 35.5,33" fill="#ffffff" opacity="0.3"/>

    <!-- Small green tree on grassy base -->
    ${toyTree(32, 48.2, 0.92, 'lime')}
  `);
}

function renderTransit(p: string): string {
  const defs = [
    linearGrad(`${p}roof`, 16, 17, 48, 32, [
      ['0%', '#ffffff'],
      ['100%', '#d7e7f7'],
    ]),
    linearGrad(`${p}tealSide`, 23, 30, 49, 44, [
      ['0%', '#15cfc2'],
      ['100%', '#098787'],
    ]),
    linearGrad(`${p}tealNose`, 13, 30, 23, 46, [
      ['0%', '#24ebd8'],
      ['100%', '#0ca39c'],
    ]),
    linearGrad(`${p}glass`, 15, 31, 23, 39, [
      ['0%', '#233857'],
      ['100%', '#0e1726'],
    ]),
  ].join('');

  // Short sleepers along 2:1 iso rail bed
  const sleepers = [0, 1, 2, 3, 4, 5, 6]
    .map((i) => {
      const bx = 13 + i * 5.2;
      const by = 48.5 - i * 2.6;
      return `<polygon points="${bx},${by} ${bx + 2.2},${by - 1.1} ${bx + 9.2},${by + 2.4} ${bx + 7},${by + 3.5}" fill="#7d5333"/>`;
    })
    .join('');

  return svgWrap(`
    <defs>${defs}</defs>
    <!-- Short ballasted rail bed -->
    ${isoBox(20, 54, 11, 35, 3, '#7e91ab', '#52637a', '#354357')}
    <polyline points="9.5,45.5 20,51 54.5,33.5" fill="none" stroke="#a6bad1" stroke-width="1.1" stroke-linecap="round"/>

    <!-- Wooden crossties -->
    ${sleepers}

    <!-- Gleaming silver steel rails -->
    <line x1="12" y1="47.2" x2="46.5" y2="30" stroke="#e4effa" stroke-width="1.7" stroke-linecap="round"/>
    <line x1="16.5" y1="49.5" x2="51" y2="32.2" stroke="#dce9f7" stroke-width="1.7" stroke-linecap="round"/>

    <!-- Undercarriage bogies & steel wheels -->
    <polygon points="21,44.2 48,30.7 48,33.2 21,46.7" fill="#1d2738"/>
    <circle cx="25" cy="43.8" r="2.1" fill="#9fb4cc" stroke="#2c3a4f" stroke-width="0.8"/>
    <circle cx="30" cy="41.3" r="2.1" fill="#9fb4cc" stroke="#2c3a4f" stroke-width="0.8"/>
    <circle cx="42" cy="35.3" r="2.1" fill="#9fb4cc" stroke="#2c3a4f" stroke-width="0.8"/>
    <circle cx="46.5" cy="33" r="2.1" fill="#9fb4cc" stroke="#2c3a4f" stroke-width="0.8"/>

    <!-- Passenger side wall (upper white, lower teal) -->
    <polygon points="23,33.5 49.5,20.2 49.5,27.5 23,40.8" fill="#eaf3fc"/>
    <polygon points="23,38.8 49.5,25.5 49.5,31.2 23,44.5" fill="url(#${p}tealSide)"/>
    <!-- Crisp orange-amber livery pinstripe -->
    <line x1="23" y1="38.8" x2="49.5" y2="25.5" stroke="#ff9924" stroke-width="1.2"/>

    <!-- Dark passenger windows & commuter door -->
    <polygon points="24.8,33.2 29.8,30.7 29.8,34.4 24.8,36.9" fill="#172438"/>
    <polygon points="31.2,30 36.2,27.5 36.2,31.2 31.2,33.7" fill="#172438"/>
    <polygon points="37.6,26.8 41.2,25 41.2,33.2 37.6,35" fill="#128c88" stroke="#c7f5f2" stroke-width="0.6"/>
    <polygon points="38.2,27.3 40.6,26.1 40.6,29.5 38.2,30.7" fill="#1b2c45"/>
    <polygon points="42.6,24.3 47.6,21.8 47.6,25.5 42.6,28" fill="#172438"/>
    <!-- Window cyan reflection glints -->
    <polygon points="25.3,33.3 28.5,31.7 26.5,35.7 25.3,36.3" fill="#7ae8ff" opacity="0.5"/>
    <polygon points="31.7,30.1 34.9,28.5 32.9,32.5 31.7,33.1" fill="#7ae8ff" opacity="0.5"/>
    <polygon points="43.1,24.4 46.3,22.8 44.3,26.8 43.1,27.4" fill="#7ae8ff" opacity="0.5"/>

    <!-- Sleek white roof + teal AC pod -->
    <polygon points="16.5,29.8 42.5,16.8 49.5,20.2 23,33.5" fill="url(#${p}roof)" stroke="#ffffff" stroke-width="0.7" stroke-linejoin="round"/>
    ${isoBox(37, 23, 4.5, 9, 2, '#57f2e5', '#17c7b9', '#0b8f8c')}

    <!-- Aerodynamic front cab nose (white crown, dark wraparound windshield, teal lower nose) -->
    <polygon points="16.5,29.8 23,33.5 22,44.8 13.5,40.5" fill="#ffffff"/>
    <!-- Teal lower nose apron -->
    <polygon points="14.2,37.2 22.4,41.3 22,45.2 13.5,40.9" fill="url(#${p}tealNose)"/>
    <line x1="14.2" y1="37.2" x2="22.4" y2="41.3" stroke="#ff9924" stroke-width="1.2"/>

    <!-- Dark wraparound front windshield -->
    <polygon points="16.2,31 22.4,34.1 21.8,39.2 14.8,35.7" fill="url(#${p}glass)" stroke="#70ede3" stroke-width="0.6" stroke-linejoin="round"/>
    <!-- Windshield reflection slash -->
    <polygon points="16.6,31.6 19.6,33.1 17.4,36.6 15.4,35.6" fill="#7ceeff" opacity="0.55"/>

    <!-- Glowing front headlights -->
    <ellipse cx="15.8" cy="39.8" rx="1.4" ry="1.05" fill="#fff480" stroke="#ffffff" stroke-width="0.4"/>
    <ellipse cx="20.4" cy="42.1" rx="1.4" ry="1.05" fill="#fff480" stroke="#ffffff" stroke-width="0.4"/>

    <!-- Crisp specular glint -->
    ${glintStar(23, 30.5, 2.4, '#ffffff')}
  `);
}

const RENDERERS: Record<string, (p: string) => string> = {
  1: renderRoad,
  2: renderResidential,
  3: renderCommercial,
  4: renderIndustrial,
  5: renderParks,
  6: renderUtilities,
  8: renderServices,
  0: renderBulldoze,
  16: renderTransit,
  logo: renderLogo,
};

export function art(key: string | number): string {
  const render = RENDERERS[String(key)];
  if (!render) {
    return '';
  }
  return render(`cs${++uid}-`);
}

export function mixedIcon(): string {
  const p = `mx${++uid}-`;
  const defs = [
    linearGrad(`${p}shopL`, 15, 34, 33, 50, [
      ['0%', '#fff3d6'],
      ['100%', '#efd09b'],
    ]),
    linearGrad(`${p}shopR`, 33, 34, 50, 50, [
      ['0%', '#e0be86'],
      ['100%', '#b58d54'],
    ]),
    linearGrad(`${p}terrace`, 16, 23, 48, 36, [
      ['0%', '#78f04a'],
      ['100%', '#2aa334'],
    ]),
    linearGrad(`${p}twrL`, 20, 12, 31, 32, [
      ['0%', '#b87cff'],
      ['100%', '#7a36e0'],
    ]),
    linearGrad(`${p}twrR`, 31, 12, 41, 32, [
      ['0%', '#7834d4'],
      ['100%', '#42168a'],
    ]),
  ].join('');

  // Striped awning quads along front-left storefront (6 alternating coral & cream stripes)
  let frontAwning = '';
  for (let i = 0; i < 6; i++) {
    const t0 = i / 6;
    const t1 = (i + 1) / 6;
    const ax0 = 16.5 + t0 * 15;
    const ay0 = 33.8 + t0 * 7.5;
    const ax1 = 16.5 + t1 * 15;
    const ay1 = 33.8 + t1 * 7.5;
    const dx = -3.1;
    const dy = 2.4;
    const topCol = i % 2 === 0 ? '#ff5430' : '#fff9ea';
    const dropCol = i % 2 === 0 ? '#cc3416' : '#e0d3b6';
    frontAwning += `<polygon points="${ax0},${ay0} ${ax1},${ay1} ${ax1 + dx},${ay1 + dy} ${ax0 + dx},${ay0 + dy}" fill="${topCol}"/>`;
    frontAwning += `<polygon points="${ax0 + dx},${ay0 + dy} ${ax1 + dx},${ay1 + dy} ${ax1 + dx},${ay1 + dy + 1.5} ${ax0 + dx},${ay0 + dy + 1.5}" fill="${dropCol}"/>`;
  }

  // Secondary striped awning along front-right shop side (4 alternating stripes)
  let sideAwning = '';
  for (let i = 0; i < 4; i++) {
    const t0 = i / 4;
    const t1 = (i + 1) / 4;
    const bx0 = 34.5 + t0 * 10;
    const by0 = 41.2 - t0 * 5;
    const bx1 = 34.5 + t1 * 10;
    const by1 = 41.2 - t1 * 5;
    const dx = 2.5;
    const dy = 2.1;
    const topCol = i % 2 === 0 ? '#ff5430' : '#fff9ea';
    const dropCol = i % 2 === 0 ? '#b82b12' : '#d1c2a3';
    sideAwning += `<polygon points="${bx0},${by0} ${bx1},${by1} ${bx1 + dx},${by1 + dy} ${bx0 + dx},${by0 + dy}" fill="${topCol}"/>`;
    sideAwning += `<polygon points="${bx0 + dx},${by0 + dy} ${bx1 + dx},${by1 + dy} ${bx1 + dx},${by1 + dy + 1.4} ${bx0 + dx},${by0 + dy + 1.4}" fill="${dropCol}"/>`;
  }

  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64" aria-hidden="true">
    <defs>${defs}</defs>
    <!-- Sidewalk plaza base -->
    ${isoBox(32, 57, 23, 23, 3.8, '#cfdbe8', '#7d92ad', '#4f637d')}
    <polyline points="9.5,41.7 32,53.2 54.5,41.7" fill="none" stroke="#eef6ff" stroke-width="1.2" stroke-linecap="round"/>

    <!-- Warm street-level storefront podium -->
    ${isoBox(33, 50.5, 18, 17, 12.5, '#f2e3c6', `url(#${p}shopL)`, `url(#${p}shopR)`)}

    <!-- Inviting lit shopfront display windows & door -->
    <polygon points="17,37.8 25.8,42.2 25.8,46.8 17,42.4" fill="#ffe169" stroke="#304154" stroke-width="0.9"/>
    <polygon points="17.6,38.4 21.5,40.3 19.2,43.2 17.6,42.4" fill="#fffbe0" opacity="0.75"/>
    <polygon points="27.2,42.9 31.2,44.9 31.2,49.6 27.2,47.6" fill="#2cc2d4" stroke="#26384a" stroke-width="0.8"/>
    <polygon points="35.2,43.6 44.5,39 44.5,43.4 35.2,48" fill="#ffd257" stroke="#304154" stroke-width="0.8"/>
    <polygon points="45.8,38.4 48.6,37 48.6,41.4 45.8,42.8" fill="#6be2ff" stroke="#304154" stroke-width="0.7"/>

    <!-- Crisp striped storefront awnings -->
    ${frontAwning}
    ${sideAwning}

    <!-- Lush green terrace deck on storefront roof -->
    <polygon points="32,21.5 48.2,29.6 33,37.2 16.8,29.1" fill="url(#${p}terrace)" stroke="#9aff70" stroke-width="0.9" stroke-linejoin="round"/>
    <!-- Terrace hedge & miniature tree on front-right deck -->
    <circle cx="42.5" cy="31.8" r="2.6" fill="#1d852b"/>
    <circle cx="41.8" cy="30.2" r="2.4" fill="#4cd943"/>
    <ellipse cx="41.2" cy="29.4" rx="1.3" ry="0.9" fill="#9eff6b"/>
    <circle cx="35.2" cy="34.2" r="1.9" fill="#32b838"/>
    <circle cx="33.2" cy="34.8" r="1.5" fill="#6ef046"/>

    <!-- Purple apartment tower rising above terrace -->
    ${isoBox(31, 32, 10.5, 10, 17, '#e8c7ff', `url(#${p}twrL)`, `url(#${p}twrR)`)}

    <!-- Purple rooftop trim & penthouse crown -->
    ${isoBox(31, 15, 11.2, 10.7, 2.2, '#f2d9ff', '#b26bff', '#7a34d6')}
    ${isoBox(31, 12.6, 5.5, 5, 2.2, '#fae8ff', '#c285ff', '#8d4be8')}

    <!-- Warm glowing apartment windows -->
    ${isoWindows(22, 14.8, 3, 3, 1, 0.5, 2.0, 2.4, 0.9, 1.8, '#ffe678')}
    ${isoWindows(32.5, 16.8, 2, 3, 1, -0.5, 2.8, 2.4, 1.1, 1.8, '#ffd257')}
    <polygon points="20.5,16 31,21.2 31,24.2 20.5,19" fill="#ffffff" opacity="0.22"/>

    <!-- Tiny rooftop green planter & specular glint -->
    <circle cx="34.5" cy="11.2" r="1.4" fill="#4cd943"/>
    ${glintStar(38.5, 8.2, 2.3, '#ffffff')}
  </svg>`;
}
