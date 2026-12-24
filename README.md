# Zoneborough

An original, real-time city simulation for WebGL 2 browsers. The opening city is **Port Azure**, with 3,728 residents, working utilities, an industrial district, and a suspension bridge. Use the menu next to the city name to rename it, save, regenerate the starter, or begin with an empty valley.

## Run locally

Use Node.js 22.12+ (tested on 24) and npm. From this directory:

```sh
npm ci
npm run dev
```

Open http://localhost:5186 on the server machine. `npm run build` creates a static client in `dist/`; `npm start` serves it with the standalone Node server (`server/index.ts`, run via `tsx`, with `/healthz` and HTTP range support for audio) on port 4186 (or `PORT`), and `npm run preview` serves it via Vite on port 4186. Both the development and preview servers listen on the network. Use only on a trusted network. Static hosting alone supports solo play, not rooms. For other hostnames, configure Vite's allowed hosts. The reverse proxy must forward WebSocket upgrades for `/city-room` and preserve the host header. For remote play use HTTPS with WSS, especially with AI access enabled.

## Downtown architecture

High-density homes, offices and mixed-use lots can develop into twelve additional tower designs, from twisting glass and tapered spires to skybridges, planted terraces and rooftop restaurants. The site and terrain determine the design, so it stays consistent when you reload, change cameras or play together. From stage three, matching adjacent lots can share a taller tower on two tiles (either direction) or on a 2×2 block. Only a few mature sites grow exceptionally tall. Inspect a shared tower for its total residents, jobs and footprint. Each lot retains its original capacity and zoning. Clearing or rezoning a single tile breaks up the tower without removing the other lots. Existing cities get the new architecture without rezoning or resetting development.

## Getting started, rewards and saves

- **First visit:** choose the tour, an empty coast or Port Azure as it stands. **How to play** starts the tour again.
- **Milestones:** reaching 500, 1,000, 5,000 and 10,000 residents earns money and unlocks the clock tower, grand obelisk, opera house and sky needle. Cities already past a milestone keep the landmark but aren't paid again.
- **Money:** the game warns you when funds will run out within three months. **City overview** shows how long they'll last.
- **Saves:** the city saves in this browser as you play, and six earlier saves are kept a few minutes apart. **Your city → Restore an earlier save** brings one back and keeps a copy of the city it replaces.
- **Backups:** **Your city → Download a backup** writes a `.zoneborough.json` file with the city, its regions and settings. The iPhone and iPad app reads and writes the same file.

## Regions and cities

Press `R`, use **Regions** on the minimap or open **City name → Regions**. A region contains your current home city and four playable interpretations of real locations. The terrain, distances, street networks and populations are deliberately compressed; these are not survey maps. Use **Map layers** for the city-specific camera shortcuts.

- **New York City:** Manhattan and Central Park, the Hudson and East Rivers, outer boroughs, harbor crossings and subway corridors.
- **San Francisco Bay:** the peninsula, Marin headlands, a suspension bridge at the Golden Gate, Golden Gate Park and the East Bay.
- **Seattle & Puget Sound:** Elliott Bay, the Ship Canal, Lake Union, Lake Washington, a waterfront skyline and an observation tower.
- **Los Angeles Basin:** a coastal plain, mountain ridges, freeway corridors, the river and southern harbors.

Choose a city on the regional diagram and select **Play**. Each city keeps its own map, buildings, finances, policies and clock. The city you leave saves in this browser; only the active city advances. To start a neighboring city from scratch, choose **Build a city here**, enter a name and select the landscape. Each region can add two such local cities. **New region** creates another independent group with an empty home city. Switch groups with the selector. Starting a fresh starter city or empty valley also creates a new region instead of overwriting an old save. The limit is eight groups subject to browser storage. Stop Autopilot or leave multiplayer before changing the active city.

### Connect neighboring cities

Select another city in the current region. **Road link** costs $1,200 to build and $24 per city per month. **Rail link** costs $2,800 to build and $55 per city per month. The initiating city pays the one-time price. Both cities need a road for road service, or two active train/subway stations each for rail service. Select a connected link again to remove it, without a refund.

Regional links are off-map commuter and freight routes, shown as solid gold roads and dashed blue railways on the diagram. They use the other city's last saved population, jobs and transport census. Road capacity falls with congestion. Revenue, operating costs, and access to outside workers and markets affect both cities as you play them. View totals in **City overview**. These are aggregate intercity flows, not vehicles driven in real time across a contiguous world.

### Downtown and outskirts

The starter and examples have dense cores, mid-rise neighborhoods and lower-density outskirts. Nova uses distance to the city's center when proposing districts and infill. Choosing a density explicitly still overrides Nova. For an existing solo city, **Map layers → Plan downtown density** previews an optional citywide rezoning. **Only raise density** preserves dense outer lots. Redevelopment vacates affected lots, so review the price and displaced residents before applying. Cancel for no change, or use Ctrl/Cmd+Z for a single undo before leaving that city. Existing saves load unchanged.

The four example saves ship as a lazy-loaded catalog. To regenerate them from the deterministic city builder after terrain or layout changes, use `npm run cities`. Do not hand-edit the catalog.

## Play

- Drag to pan. Select the hand above Zoom or press `P` to pan faster while suspending the build tool. Press it again to return to your selection. Scroll or pinch to zoom. Right-drag to orbit in 3D. Use the upper-right controls to switch to top-down 2D or orthographic isometric projection. The map opens a larger regional view; click to travel. **Map layers** has shortcuts to mountains, a lake, and the coast.
- Select a tool and drag. Roads and tracks follow right-angle paths. Zones paint rectangles. The preview charges for valid lots only. Right-click, press Escape, or use the tool's × to stop. Shift-drag pans while building. Click a lot with no tool selected to inspect it.
- Start on the plains. Place a road, zone housing within two tiles of it, then balance shops and factories with workers. New zones start as empty, surveyed lots. After 2–4 game months of adequate road access, utilities and happiness, they open in stages. Check a lot to see its status. Only occupied lots provide residents, jobs and tax income. Check demand and the monthly budget. Wind turbines and water towers provide capacity for 4,000 and 7,000 people each. Utilities are citywide; power and water shortages stop upgrades. Parks and services help neighborhoods grow.
- **Zoning:** choose Low, Medium or High density for residential, commercial, industrial or mixed-use lots. Mixed use (purple) combines apartments and shops. Draw a different density over existing lots to upzone or downzone them. Mixed use can replace any residential or commercial zone. Rezoned lots start empty and redevelop over time. A vacant lot can be replaced by a road or railway without bulldozing. Low residential stays one detached home for 2–6 people even at the highest development level. Upgrades add improvements to the home, not apartments. Nova cannot rezone existing homes. Manual density choices are available from the start. Nova begins adding schools at 6,500 people, dense homes at 35,000 and dense offices at 55,000 in its district plans. Transit hubs unlock at 16,000. The last rank is **Megacity** at a million residents.
- **Campuses:** choose a footprint before placement. Inspect or bulldoze the whole site from any of its tiles. Under **Services**, choose **Education** for schools (2×2), high schools, universities and libraries; **Civic** for City Hall, hospitals, police and fire stations; **Attractions** for museums, stadiums and zoos; or **Transport** for seaports, freight yards, airports (6×6 or 8×8) and hubs. Choose **Parks → Beach** for a public beach. Both beaches and seaports need flat land sharing an edge with water. Shipping yards provide more jobs once there is a seaport.
- **Utilities:** choose a 3×3 or 4×4 footprint. Coal supplies 24,000 or 32,000 residents and produces local smog. Nuclear supplies 100,000 or 135,000 without smog. The size picker shows build and running costs. Existing 2×2 plants still work in older saves.
- **Roads:** select a road and open **Bridge · Auto**. Choose Beam, Golden Gate, Cable-stayed, Arch or Truss, then draw straight across water. The same picker works for tracks, high-speed and elevated lines. Choosing a style costs nothing extra. To restyle, trace the existing crossing with the same tool and direction. Turns and intersections keep their normal decks. Auto preserves previous choices on upgrades. For the original crossing, open **Regions → San Francisco Bay → Map layers → Golden Gate Bridge**. Drag one-way roads in the travel direction. Avenues add capacity; freeways move more traffic. Elevated freeways can cross existing roads and rail. Draw a new type over existing pavement to upgrade in place. Roads clear buildings in the way. Check the red preview before releasing: a hit on one tile removes the entire site for $5 per cleared tile, in addition to paving costs. Undo restores the whole site. Vacant zoning has no demolition fee. Straight extensions from streets to avenues or freeways taper automatically. At T-junctions traffic can take either branch. Connect a ground-level freeway to a straight elevated endpoint on clear land for an automatic one- or two-tile ramp. Keep the ramp approach free of other tracks and water. Perpendicular road and rail crossings automatically raise the road for a $60 surcharge. The tracks below stay connected. Use **Curve** (`C`) for a swept path, and **Flip** (`F`) to bend the other way. Ordinary and elevated right-angle street elbows round automatically, as do railway bends.
- **Transit:** place at least two bus stops on roads with a return path. Drag **Transit → Tracks** across a river, lake or sea to create a rail bridge automatically. Track costs $20 per land tile and $40 per bridge tile. The drag preview displays the number of bridge tiles and total price. Put two or more stations on connected land tiles at the ends of the line. Choose **High speed** to build express rail ($85 per tile, $170 over water) or upgrade standard tracks. **Elevated** crosses roads and water; place **Train station** directly on a flat raised section. To descend, end the elevated line on clear, dry land immediately beside a surface track, aligned in the same direction. Keep one tile clear beyond the last road for the ramp.
- **Subway:** choosing **Subway**, **Subway stop** or **Portal** opens the underground map. Press `U` to toggle it, or click **Surface** to return to the previous camera. Draw tunnels beneath buildings, water or hills; add stops on land. Start a tunnel on the last tile of a surface track and extend it away from the track for a free automatic connection. A tunnel passing under a through line stays independent until you place a **Portal** at the intersection. Violet shows subway routes, cyan surface tracks, coral elevated tracks, and gold diamonds mark portals. Check connected stops, riders, and congestion in **City overview**. Demolition removes elevated structures, bus stops, underground infrastructure, then the surface, one layer per action.
- Keyboard: `1`–`9` and `0` select construction tools in toolbar order; arrows move a tile cursor; Enter inspects/builds; `WASD` pans; `Q/E` rotates; `Page Up/Down` tilts. In 3D, buttons and keys ease to their targets while right-drag stays direct. Reduced motion makes angle changes immediate; `+/-` zooms; `H` centers; Space toggles time; Ctrl/Cmd+Z undoes. Single-key shortcuts, motion and blur can be turned off in Settings.

### Background music and materials

Click the **music note** beside the camera controls or press `M` to play or pause the soundtrack. **Settings → Soundtrack** has skip, mute, and volume controls. Music is local to each player. It only downloads after playback is requested, pauses in background tabs, and cycles through the playlist. The first song is selected at random from all twelve tracks. Pausing keeps your place, and changing the lighting while playing cues a matching song. If a file fails to load, the player tries the next song. The original three Lyria recordings are:

- [Breakwater Boulevard](public/music/breakwater-boulevard.mp3) (3:14) — daylight, jazz fusion
- [Promenade at Six](public/music/promenade-at-six.mp3) (3:11) — golden hour, bossa nova
- [Lanterns on the Viaduct](public/music/lanterns.mp3) (3:09) — night, marimba and chamber strings

Nine additional Lyria pieces round out the score: Tramway Gardens, Copper Horizon, After the Rain, Sunlit Crossings, Westbound, Midnight Transfer, Market Street, Hilltop Waltz and Lighthouse Hours.

Five short effects extracted from original Omni clips cover construction, paving, rail bells, demolition and waterfront ambience. **Settings → Sound effects** is independent of the soundtrack; the harbor layer can be disabled separately.

Twelve Nano Banana texture maps in [public/materials](public/materials/) provide masonry, glass, roofing, metal, road, paving, wooden decking, foliage and terrain surfaces. They are compressed 512×512 WebP maps with mipmapping and material-specific UVs. Balanced and High detail modes use them; Performance mode keeps the original flat material colors. Neither music nor texture rendering requires API credentials or model calls.

### Traffic

Select **Map layers → Traffic** for per-segment congestion (green under 25%, yellow 25–44%, orange 45–69%, red 70% or more). Click a road to inspect estimated peak-hour trips and congestion. **City overview** shows the trip-weighted citywide result and congested segments.

This is an aggregate peak-hour model, not a simulation of every driver. Occupied housing generates commutes and local journeys; workplaces generate destination demand, service traffic and deliveries. A routing graph keeps overpasses separate and permits one-way links only in the correct direction. Trips are distributed among reachable job districts according to jobs and travel time. Local access to active transit lowers car use. Per-road volumes are compared with that road's capacity. Busy routes carry more of the visible vehicle sample, slow it down, and affect growth on their own frontage. Unused pavement doesn't lower congestion elsewhere.

### City services and finance

- **City overview → Funding**: set school, hospital, fire/police and recreation funding to 50–150% of normal upkeep. Funding affects the strength and reach of built facilities. Air pollution originates around factories, ports, airports, coal plants and traffic. The clean air ordinance reduces the non-traffic contribution by 45% at a monthly cost. Parks help nearby homes. The host controls policies in a shared room.
- **Municipal bond**: borrow $5,000, then repay $150 per month for 36 months ($5,400 total). Only one bond can be outstanding. These payments reduce the monthly balance.
- **City overview → Trends**: the last 24 months of population, monthly net revenue, happiness, congestion and daily rides. Select an advisor tip to jump to an affected area. Map layers show land value, pollution, zoning density and service coverage. Click a zoned lot to inspect its scores. Land value, local services, pollution and transit affect development.
- **Rail**: catchment is deduplicated within each network. For commuting benefits, connect two served stops on a line with homes and workplaces. City overview distinguishes daily riders from estimated peak car trips avoided by rail. Disconnected lines and empty stations do not relieve car traffic. Nova considers whole, affordable routes, including elevated rail and subways, and tests service gains on a simulation copy before committing.

### Lighting and camera detail

Click the **date and sun** in the top toolbar, press `L`, or use **Settings → Time of day** to switch between day, sunset and night. Lighting is saved locally and does not advance the simulation or affect other players. Zooming in adds beveled façades, dimensional sills, frames and room shading. Reflective windows use a local scene height and color map to approximate nearby buildings, water, and sky. Beach sand is shaded onto the sloping terrain and blends into a shallow surf band. The renderer caches contact shading and a mirrored view of the skyline, then distorts its reflection with live ripples. Streetlights, illuminated windows and bridge lights come on after daylight. Performance mode skips the contact shading, reflections and blur.

### Grow city

Click **Grow city** (sparkles icon) for an on-demand expansion in solo play or as a room host. Pick **1, 2, or 4 blocks** and prioritize homes, jobs or balanced growth. Nova previews streets, buildings and parks on the map with the cost and estimated population and job capacity after construction. Up to 64 buildable lots are added, plus connecting roads. A district can only occupy free, flat land connected to the road network, unless it establishes the first roads on an empty map. The plan includes utility capacity where needed and reserves some cash.

No funds are spent until you click **Zone district**. Use **Change plan** to reconsider, or undo an entire district with Ctrl/Cmd+Z. The game rechecks cost and availability before approval to prevent partial builds. A local planner works without credentials on the game server. When enabled, Gemini selects among prevalidated multi-block layouts in one request per preview, using the priority and predicted outcomes. The preview identifies the actual planner. Solo players can check **Use Gemini** on an approved browser. In a shared city the host authorizes the room at creation.

### Resolve growth

When utilities run short, choose **Resolve growth → Ask Gemini to resolve** for a one-request proposal, or preview a free local fix. Nova compares empty, buildable sites and the power and water needed by current residents and connected lots awaiting construction. It can also suggest connecting isolated lots or adding a neighborhood park for low happiness. Check the site, cost and added capacity, then select **Build fix**. No lots are cleared. Undo reverses the purchase. A failed model request does not automatically spend city funds or substitute another plan.

## AI Autopilot · play alongside Nova

In a solo city, choose **Grow city → AI Autopilot** or **Settings → AI Autopilot**. Choose Gemini 4 Neon in an approved browser, or select the local planner. Switch Autopilot **On**. Nova starts planning right away, whether or not the tab stays open. Switch it **Off** to cancel pending work and keep everything already built.

- **Schedule:** Nova’s badge, Grow city, and the Autopilot panel show the countdown in real time. During a move you see planning or construction progress instead. A paused session shows a reason and has no next turn. After a server restart, **Resume Autopilot** keeps the session’s settings, or **Turn off** stops it. Older saved sessions retain their original limit until you switch Off and On again.
- **Development:** Nova mixes densities and land uses across a neighborhood. Quieter edges favor detached homes; active transit and major streets favor denser shops, apartments and mixed-use blocks. Every fourth turn beginning with turn two, Nova evaluates linked rail projects; if none are viable it considers ordinary services instead.
- **Expansion:** On the first and every other turn after that, Nova compares connected districts instead of individual maintenance purchases. If land, finances or city conditions prevent expansion, it can address those needs instead. **Expand now** requests a district between scheduled turns. It first checks for an affordable site, then uses at most one Gemini call. New streets connect to existing roads, and a short additional street can bring road access to stranded zones without clearing them. Power and water allowances include a buffer for other neighborhoods growing at the same time. Keep the clock running so the new lots can open in 2–4 months.
- **District blueprints:** the `#district=market`, `#district=mixed` and `#district=garden` link fragments open an unbilled solo preview on the current map. A blueprint includes no private city data or session identifiers. Review the placement and cost and click **Zone district** to apply; undo restores the whole purchase.
- **See the AI player:** the blue cursor previews Nova’s next move. Click Nova’s activity badge and **Show Nova’s work on the map** to jump to the current or most recent site. Otherwise the camera stays under your control.
- **Build together:** a district is built in small groups of up to eight tiles. Roads and utilities precede zoning. Each group is rechecked and paid for from the same treasury you use. Nova can’t bulldoze existing buildings. If a site or budget changes, Nova keeps completed work and skips the conflicting part. The AI can also add services, save money, or adjust taxes by one point within or toward the 7–12% range.
- **One clock:** the server plans again about a minute after completing a turn. Playing, hiding the tab and returning do not restart that schedule. While connected, the normal speed controls govern time. Pausing time does not disable Nova. With the page closed, the server runs up to four game months per turn and stops before a projected negative treasury. Reopen the game in the same browser to continue and review progress.
- **Safety and privacy:** Gemini gets numeric statistics and candidate descriptions, not the full map, browser credential or city name. Each plan uses at most one Gemini request, not one per tile. New activations have no default call or turn cap. Gemini continues planning with the page closed; turn Autopilot off to stop it. Errors, lost approval, configured quotas and an unsafe treasury can still pause planning. It never silently switches to local rules. Local mode runs without Gemini or a turn cap. The server must stay running, and restarting it pauses automation. Turn Autopilot off before starting a different city or joining a room.
- **Storage:** the browser holds a private recovery token separate from city exports and room invites. Clearing browser data can prevent recovery. The server stores checkpoints outside the web root under `~/.local/state/cityscape/` for up to seven days after disconnect. Switching off removes the checkpoint and keeps the latest browser save. Use HTTPS/WSS for remote play.

## Co-op and the automated builder

Open the **two-person** icon on the left or **Settings → Multiplayer and AI**. Create a room with a copy of the current city. Share the invite link or room code with players who can reach the same server. Anyone with that code can edit and spend. Invite trusted players only. The server runs a single shared clock, validates construction, and broadcasts the new state. Only the host controls taxes, time, and Nova. The host role transfers on departure; AI is stopped and Gemini access is not transferred.

Rooms are in memory (up to 16 players, 30 minutes empty or six hours total by default) and disappear on server restart. **Keep as solo city** replaces the browser's solo save with a copy of the shared city and disconnects. **Leave** restores the previous solo city. Solo saves use local storage for this origin, not a cloud account.

**Add AI builder** invites Nova, who takes a turn roughly every 12 seconds while the clock runs. No key is needed for the local planner. It considers connected streets, utilities, demand, services, and affordability. Nova pays the same construction costs as a human and cannot bulldoze. It does not run when the room is empty or paused.

### Optional Gemini planning

Use a server-owned credential authorized for this game. Set the variables shown in [.env.example](.env.example) via the server environment or an untracked `.env.local`, then restart the server:

- `CITYSCAPE_ENABLE_GEMINI=1` opts in to API usage.
- `GEMINI_MODEL=gemini-4-neon` selects the requested model; the API project must have access. Autopilot requires this exact model, the opt-in flag and a server-side API key.
- `GEMINI_API_KEY` is the server-only Gemini Developer API credential. Never put this value in a `VITE_` variable, browser prompt, invite, or source control.

**One-time browser approval:** choose a Gemini action in Zoneborough. On your first use, the game displays a command with your browser’s public ID. Only run it for your own browser in the cityscape folder on the server. For example, replacing `BROWSER_ID` with the displayed 24-character ID:

```sh
npm run approve-device -- BROWSER_ID
```

Try the action again. The approved browser will be recognized on future visits. To withdraw permission, run `npm run revoke-device -- BROWSER_ID` in the same folder. Approval is checked before Gemini requests; an invite does not grant a guest access. Browser data is scoped to the game origin. Clearing it or changing address requires a fresh approval. The approval ID is a fingerprint, not the private browser credential. Only the server owner can change approvals. Use HTTPS/WSS when connecting remotely. Existing `CITYSCAPE_AI_ACCESS` settings are ignored.

Gemini receives a structured summary of game stats and legal candidate actions, not player or city names. The server validates the selected option again before building. Activity labels distinguish `gemini`, `local`, and `fallback`. A disabled or unconfigured room uses local rules. A timeout or rejected model response triggers a local fallback. No turn or request count limit is set by default. Explicit server budgets, browser approvals, request spacing and provider quotas still apply.

## Verification and performance

```sh
npm run typecheck
npm test
npm run format:check
npm run benchmark
npm run test:e2e
```

The Autopilot and timer browser suites use separate loopback-only previews on ports 4196 and 4198 and a mocked Gemini response. It verifies simultaneous building, closes a real Chrome tab, verifies an unattended decision, reopens the city and checks the recap and both switch directions. The region suite checks all four cities, reloads, road and rail links, new regions and small screens on port 4199. `npm run test:e2e` builds once and runs all browser suites; `test:browser`, `test:away` and `test:regions` can also be run individually against an existing `dist/` build.

The browser suite runs a temporary preview on port 4186 and uses system Chrome (`CHROME_PATH`, default `/usr/bin/google-chrome`). It checks the real built app, including local saves, camera controls, construction, connected stops, two independent browsers, a local AI move, host transfer and loading a large city. Model calls are tested with mock responses only; the tests never require or spend a real API key.

The simulation uses 160×160 typed-array tile layers, cached transport connectivity, neighborhood prefix sums, and aggregate occupancy rather than an object per resident. The benchmark constructs a dense synthetic city and times 200 simulation months separately from rebuilding connectivity and saving/loading. This is **not** a graphics frame-rate benchmark. Vehicles are a bounded visualization of activity, not the route of every resident. The renderer batches instanced geometry, selects detail per visible chunk, and caches scenery color and depth so moving vehicles and water can render without redrawing the whole city. Performance mode reduces the resolution and turns off lens blur.
