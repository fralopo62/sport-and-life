// ==================== LÓGICA PRINCIPAL DE SPORT & LIFE (NEON, MAPAS Y UI) ====================

function escapeJsSingleQuote(val) {
    return String(val ?? '')
        .replace(/\\/g, '\\\\')
        .replace(/'/g, "\\'");
}

function setSportLifeMapsKey(newKey) {
    const raw = (newKey || '').trim();
    const clean = raw === 'TU_CLAVE_DE_GOOGLE_MAPS' ? '' : raw;
    try {
        if (clean) {
            localStorage.setItem('sportlife_maps_key', clean);
        } else {
            localStorage.removeItem('sportlife_maps_key');
        }
    } catch (e) {}
    window.location.reload();
}

const CORRECT_PIN = "123456";
const DEFAULT_NEON_API_URL = 'https://sport-and-life-api.k2francisco.workers.dev';
const DEFAULT_NEON_API_KEY = '';

function getNeonConfig() {
    let url = DEFAULT_NEON_API_URL;
    let key = DEFAULT_NEON_API_KEY;
    try {
        const params = new URLSearchParams(window.location.search);
        const qUrl = (params.get('neon_url') || '').trim();
        const qKey = (params.get('neon_key') || '').trim();
        if (qUrl) localStorage.setItem('sportlife_neon_url', qUrl);
        if (qKey) localStorage.setItem('sportlife_neon_key', qKey);
        url = (localStorage.getItem('sportlife_neon_url') || url || '').trim();
        key = (localStorage.getItem('sportlife_neon_key') || key || '').trim();
    } catch (e) {}
    return { url, key };
}

function setSportLifeNeonConfig(url, key = '') {
    try {
        if ((url || '').trim()) {
            localStorage.setItem('sportlife_neon_url', url.trim());
        } else {
            localStorage.removeItem('sportlife_neon_url');
        }
        if ((key || '').trim()) {
            localStorage.setItem('sportlife_neon_key', key.trim());
        } else {
            localStorage.removeItem('sportlife_neon_key');
        }
    } catch (e) {}
    window.location.reload();
}

async function neonQuery(sqlOrPayload, params = []) {
    const { url, key } = getNeonConfig();
    if (!url) {
        throw new Error('Neon no configurado');
    }
    const headers = { 'Content-Type': 'application/json' };
    if (key) {
        headers['Authorization'] = `Bearer ${key}`;
        headers['Neon-Connection-String'] = key;
    }
    const body = typeof sqlOrPayload === 'string'
        ? JSON.stringify({ query: sqlOrPayload, params })
        : JSON.stringify(sqlOrPayload);

    const resp = await fetch(url, { method: 'POST', headers, body });
    if (!resp.ok) {
        throw new Error(`HTTP ${resp.status}`);
    }
    const json = await resp.json();
    if (Array.isArray(json)) return json;
    if (Array.isArray(json.rows)) return json.rows;
    if (Array.isArray(json.data)) return json.data;
    return [];
}

let activeFilterUser = 'Toda la familia';
let googleMapInstance = null;
let googlePolylineInstance = null;
let detailChartInstance = null;
let detailSpeedChartInstance = null;
let fetchedActivities = [];
let visibleActivities = [];
let profilesById = new Map();
let currentAvatarImgId = null;
let currentAvatarMemberName = null;
let lastDetailTrackpoints = [];
let isUploadingRoute = false;
let __handledDeepLinkActivityId = null;

const AVATARES_DEFAULT = {
    'Francisco López': 'https://images.unsplash.com/photo-1534528741775-53994a69daeb?auto=format&fit=crop&w=150&q=80',
    'Ana María Gil': 'https://images.unsplash.com/photo-1544005313-94ddf0286df2?auto=format&fit=crop&w=150&q=80',
    'Marina López': 'https://images.unsplash.com/photo-1517841905240-472988babdf9?auto=format&fit=crop&w=150&q=80',
    'Philipp Singer': 'https://images.unsplash.com/photo-1507003211169-0a1dd7228f2d?auto=format&fit=crop&w=150&q=80'
};

const AVATARES = { ...AVATARES_DEFAULT };
let neonAvatarsByMember = {};

const KNOWN_LABELS = {
    'k2francisco@gmail.com': 'Francisco López',
    'francisco poyatos': 'Francisco López',
    'anagildorado1970@gmail.com': 'Ana María Gil',
    'marinalopezgil@gmail.com': 'Marina López'
};

const USER_ID_LABELS = {
    '059e1360': 'Francisco López'
};

function resolveNameByUserId(userId) {
    const uid = (userId || '').toString().trim().toLowerCase();
    if (!uid) return '';
    if (USER_ID_LABELS[uid]) return USER_ID_LABELS[uid];
    for (const [prefix, label] of Object.entries(USER_ID_LABELS)) {
        if (uid.startsWith(prefix.toLowerCase())) {
            return label;
        }
    }
    return '';
}

function normalizeDisplayLabel(raw) {
    const clean = (raw || '').trim();
    if (!clean) return '';
    const key = clean.toLowerCase();
    if (KNOWN_LABELS[key]) return KNOWN_LABELS[key];
    return clean;
}

function resolveCanonicalMemberName(name) {
    const normalized = normalizeDisplayLabel(name);
    if (AVATARES_DEFAULT[normalized]) return normalized;
    const lower = (normalized || '').toLowerCase();
    if (lower.includes('francisco') || lower.includes('k2francisco')) return 'Francisco López';
    if (lower.includes('ana') || lower.includes('anagildorado')) return 'Ana María Gil';
    if (lower.includes('marina')) return 'Marina López';
    if (lower.includes('philipp')) return 'Philipp Singer';
    return normalized;
}

function getAvatarForAthlete(name, userId) {
    const uid = (userId || '').toString().trim();
    if (uid && profilesById && profilesById.has(uid)) {
        const prof = profilesById.get(uid);
        if (prof && prof.avatarUrl) return prof.avatarUrl;
    }
    const canonical = resolveCanonicalMemberName(name);
    if (neonAvatarsByMember[canonical]) {
        return neonAvatarsByMember[canonical];
    }
    if (AVATARES[canonical]) {
        return AVATARES[canonical];
    }
    return `https://ui-avatars.com/api/?name=${encodeURIComponent(canonical || 'Atleta')}&background=1e293b&color=ff6a1a`;
}

function canEditMemberAvatar(memberName) {
    const target = resolveCanonicalMemberName(memberName);
    const active = resolveCanonicalMemberName(activeFilterUser);
    if (!active || active === 'Toda la familia') return false;
    return target.toLowerCase() === active.toLowerCase();
}

function syncAvatarPermissionsUI() {
    document.querySelectorAll('[data-avatar-owner]').forEach(btn => {
        const owner = btn.getAttribute('data-avatar-owner');
        const allowed = canEditMemberAvatar(owner);
        btn.disabled = !allowed;
        btn.classList.toggle('opacity-35', !allowed);
        btn.classList.toggle('cursor-not-allowed', !allowed);
        btn.title = allowed
            ? `Cambiar tu avatar (${owner})`
            : 'Selecciona tu perfil en la barra superior para cambiar tu propio avatar';
    });
}

function syncAllAvatarsAcrossUI() {
    const garageMap = {
        'avatar-francisco': 'Francisco López',
        'avatar-ana': 'Ana María Gil',
        'avatar-marina': 'Marina López',
        'avatar-philipp': 'Philipp Singer'
    };
    Object.entries(garageMap).forEach(([imgId, member]) => {
        const imgEl = document.getElementById(imgId);
        if (imgEl) imgEl.src = getAvatarForAthlete(member);
    });

    const activeNameEl = document.getElementById('activeUserName');
    const activeAvatarEl = document.getElementById('activeAvatar');
    if (activeNameEl && activeAvatarEl) {
        const currentLabel = activeNameEl.textContent.trim();
        if (currentLabel && currentLabel !== 'Toda la familia') {
            activeAvatarEl.src = getAvatarForAthlete(currentLabel);
        }
    }

    if (typeof renderActiveAthletesDropdown === 'function') renderActiveAthletesDropdown();
    if (typeof renderRealRanking === 'function') renderRealRanking();
    if (typeof renderFilteredFeed === 'function') renderFilteredFeed();
    syncDeviceUploadOwnerUI();
    syncAvatarPermissionsUI();
}

function formatSecondsToHM(totalSecs) {
    if (!totalSecs || isNaN(totalSecs) || totalSecs <= 0) return '1h 30m';
    const hours = Math.floor(totalSecs / 3600);
    const minutes = Math.floor((totalSecs % 3600) / 60);
    if (hours > 0) {
        return `${hours}h ${minutes}m`;
    }
    return `${minutes} min`;
}

function bootSportLifeApp() {
    try { syncDeviceUploadOwnerUI(); } catch (e) {}
    try { syncAllAvatarsAcrossUI(); } catch (e) {}
    try {
        if (sessionStorage.getItem('sportlife_unlocked') === 'true') {
            const lockEl = document.getElementById('pinLockScreen');
            if (lockEl) lockEl.classList.add('hidden');
            initCharts();
        }
    } catch (e) {}

    try {
        const { url } = getNeonConfig();
        if (url) {
            const dot = document.getElementById('neonStatusDot');
            const statusEl = document.getElementById('neonKpiStatus');
            if (dot) dot.className = "w-2 h-2 rounded-full bg-lime-400 animate-pulse";
            if (statusEl) {
                statusEl.textContent = "Neon Listo";
                statusEl.className = "text-xl font-extrabold text-[#FF6A1A] mt-1";
            }
            loadActivitiesFromNeon();
        } else {
            useFallbackData();
        }
    } catch (e) {
        useFallbackData();
    }
}

if (document.readyState === 'loading') {
    window.addEventListener('DOMContentLoaded', bootSportLifeApp);
} else {
    bootSportLifeApp();
}

async function fetchProfilesMap() {
    const map = new Map();
    try {
        const data = await neonQuery('SELECT id, display_name, avatar_url FROM profiles');
        if (Array.isArray(data)) {
            for (const p of data) {
                if (!p?.id) continue;
                const pid = String(p.id);
                const dName = normalizeDisplayLabel(p.display_name || '');
                const aUrl = (p.avatar_url || '').trim();
                map.set(pid, {
                    displayName: dName,
                    avatarUrl: aUrl
                });
                const byIdLabel = resolveNameByUserId(pid);
                const canonical = resolveCanonicalMemberName(byIdLabel || dName);
                if (canonical && aUrl) {
                    neonAvatarsByMember[canonical] = aUrl;
                    AVATARES[canonical] = aUrl;
                }
            }
        }
    } catch (e) {
        console.warn('No se pudo leer profiles en Neon:', e);
    }
    return map;
}

function resolveAthleteName(item, profileMap) {
    const uid = item.user_id ? String(item.user_id) : '';
    const mappedById = resolveNameByUserId(uid);
    if (mappedById) return mappedById;

    if (uid && profileMap && profileMap.has(uid)) {
        const prof = profileMap.get(uid);
        if (prof && prof.displayName) return prof.displayName;
    }

    const direct = normalizeDisplayLabel(item.athlete_name || item.owner || '');
    if (direct) return direct;

    if (uid) return `Usuario (${uid.slice(0, 8)})`;
    return '';
}

function getActivityIdFromUrl() {
    try {
        const params = new URLSearchParams(window.location.search);
        const id = (params.get('id') || '').trim();
        return id || null;
    } catch (e) {
        return null;
    }
}

function clearActivityIdFromUrl() {
    try {
        const url = new URL(window.location.href);
        if (url.searchParams.has('id')) {
            url.searchParams.delete('id');
            window.history.replaceState({}, '', url.toString());
        }
    } catch (e) {}
}

function mapRawActivityRow(item, idx = 0, canonicalLabelByUserId = new Map()) {
    const rawPoly = item.route_polyline || item.polyline || item.summary_polyline || item.encoded_polyline || null;
    let parsedCoords = Array.isArray(item.coords) ? item.coords : [];
    if (parsedCoords.length === 0 && rawPoly) {
        parsedCoords = decodePolylineSafe(rawPoly);
    }

    const dbGrade = Number(item.max_grade_percentage || item.max_grade || 0);
    const calculatedGrade = calculateMaxGrade(parsedCoords, item.altitudes);
    const uid = item.user_id ? String(item.user_id) : '';
    const resolvedOwner = (uid && canonicalLabelByUserId.get(uid)) || resolveAthleteName(item, profilesById);

    return {
        id: String(item.id || `local-${idx}`),
        userId: uid,
        owner: resolvedOwner,
        sport: (item.sport || item.sport_type || item.activity_type || item.type || 'Ciclismo').toString().trim(),
        title: item.title || 'Ruta Ciclismo',
        distance: Number(item.distance_km || item.distance || 0),
        duration: formatSecondsToHM(item.moving_seconds || 5400),
        elapsed_time: formatSecondsToHM(item.total_seconds || item.moving_seconds || 6300),
        elevation: Number(item.ascent_m || item.elevation || 0),
        avg_speed: Number(item.avg_speed_kmh || item.avg_speed || 0),
        max_speed: Number(item.max_speed_kmh || item.max_speed || 0),
        max_grade: dbGrade > 0 ? dbGrade : calculatedGrade,
        temperature: item.start_temperature !== undefined && item.start_temperature !== null ? item.start_temperature : '--',
        calories: item.total_calories !== undefined && item.total_calories !== null ? Number(item.total_calories) : null,
        avg_hr: item.avg_heart_rate !== undefined && item.avg_heart_rate !== null ? Number(item.avg_heart_rate) : null,
        max_hr: item.max_heart_rate !== undefined && item.max_heart_rate !== null ? Number(item.max_heart_rate) : null,
        rawStartTime: item.start_time || null,
        date: item.start_time ? new Date(item.start_time).toLocaleDateString('es-ES', { day: 'numeric', month: 'short', year: 'numeric' }) : 'Hoy',
        coords: parsedCoords,
        route_polyline: rawPoly,
        altitudes: item.altitudes || [],
        splits: Array.isArray(item.splits) ? item.splits : (typeof item.splits === 'string' ? (() => { try { return JSON.parse(item.splits); } catch (e) { return []; } })() : [])
    };
}

async function fetchSingleActivityByIdFromNeon(activityId) {
    if (!activityId) return null;
    try {
        const rows = await neonQuery('SELECT * FROM activities WHERE id = $1 LIMIT 1', [activityId]);
        if (Array.isArray(rows) && rows.length > 0) {
            return mapRawActivityRow(rows[0], 0);
        }
    } catch (e) {
        console.warn('No se pudo consultar la actividad por id en Neon:', e);
    }
    return null;
}

async function tryOpenActivityFromUrlParam() {
    const targetId = getActivityIdFromUrl();
    if (!targetId || __handledDeepLinkActivityId === targetId) return;

    let act = fetchedActivities.find(a => String(a.id) === String(targetId));
    if (!act) {
        act = await fetchSingleActivityByIdFromNeon(targetId);
        if (act && act.owner) {
            fetchedActivities.push(act);
            renderActiveAthletesDropdown();
            renderRealRanking();
            renderFilteredFeed();
            updateKpis();
        }
    }

    if (act) {
        __handledDeepLinkActivityId = targetId;
        openRouteDetailPageById(act.id);
    }
}

async function loadActivitiesFromNeon() {
    try {
        profilesById = await fetchProfilesMap();

        const rows = await neonQuery('SELECT * FROM activities ORDER BY start_time DESC');
        const allRows = Array.isArray(rows) ? rows : [];
        const statusEl = document.getElementById('neonKpiStatus');
        if (statusEl) {
            statusEl.textContent = "Conectado";
            statusEl.className = "text-xl font-extrabold text-[#FF6A1A] mt-1";
        }

        const canonicalLabelByUserId = new Map();
        for (const item of allRows) {
            const uid = item.user_id ? String(item.user_id) : '';
            if (!uid) continue;
            const resolved = resolveAthleteName(item, profilesById);
            if (resolved && !resolved.startsWith('Usuario (')) {
                canonicalLabelByUserId.set(uid, resolved);
            }
        }

        fetchedActivities = allRows
            .map((item, idx) => mapRawActivityRow(item, idx, canonicalLabelByUserId))
            .filter(act => act.owner.length > 0);

        syncAllAvatarsAcrossUI();
        updateKpis();
        await tryOpenActivityFromUrlParam();

    } catch (e) {
        useFallbackData();
    }
}

function useFallbackData() {
    document.getElementById('neonKpiStatus').textContent = "Sin conexión";
    document.getElementById('neonKpiStatus').className = "text-xl font-extrabold text-amber-400 mt-1";
    fetchedActivities = [];
    renderActiveAthletesDropdown();
    renderRealRanking();
    renderFilteredFeed();
    updateKpis();
}

function updateKpis() {
    const list = activeFilterUser === 'Toda la familia'
        ? fetchedActivities
        : fetchedActivities.filter(a => a.owner.toLowerCase() === activeFilterUser.toLowerCase());

    const totalKm = list.reduce((acc, act) => acc + (Number(act.distance) || 0), 0);
    const totalElev = list.reduce((acc, act) => acc + (Number(act.elevation) || 0), 0);
    const count = list.length;

    const distEl = document.getElementById('kpiMonthDistance');
    const elevEl = document.getElementById('kpiTotalElevation');
    const actEl = document.getElementById('kpiTotalActivities');

    if (distEl) {
        distEl.innerHTML = `${totalKm.toFixed(1)} <span class="text-sm font-normal text-slate-300">km</span>`;
    }
    if (elevEl) {
        elevEl.innerHTML = `${Math.round(totalElev).toLocaleString('es-ES')} <span class="text-sm font-normal text-slate-300">m</span>`;
    }
    if (actEl) {
        actEl.innerHTML = `${count} <span class="text-sm font-normal text-slate-300">${count === 1 ? 'ruta' : 'rutas'}</span>`;
    }
}

function renderActiveAthletesDropdown() {
    const container = document.getElementById('userDropdownMembers');
    if (!container) return;

    const counts = new Map();
    for (const act of fetchedActivities) {
        const name = (act.owner || '').trim();
        if (!name) continue;
        counts.set(name, (counts.get(name) || 0) + 1);
    }

    const activeAthletes = Array.from(counts.entries())
        .filter(([, count]) => count > 0)
        .sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0], 'es'));

    if (activeAthletes.length === 0) {
        container.innerHTML = `<div class="px-4 py-2 text-xs text-slate-500">Sin deportistas con actividades</div>`;
        return;
    }

    container.innerHTML = activeAthletes.map(([name, count]) => {
        const avatarUrl = getAvatarForAthlete(name);
        const safeName = escapeJsSingleQuote(name);
        const safeAvatar = escapeJsSingleQuote(avatarUrl);
        return `
            <button onclick="filterByUser('${safeName}', '${safeAvatar}')" class="w-full text-left px-4 py-2 text-sm text-slate-300 hover:bg-slate-800 hover:text-[#FF5CB0] flex items-center justify-between gap-2">
                <span class="flex items-center space-x-2 truncate">
                    <i class="fa-solid fa-circle text-[8px] text-[#FF6A1A]"></i>
                    <span class="truncate">${name}</span>
                </span>
                <span class="text-[11px] text-slate-400 font-mono">${count}</span>
            </button>
        `;
    }).join('');

    const activeNames = activeAthletes.map(([name]) => name);
    if (activeFilterUser !== 'Toda la familia' && !activeNames.includes(activeFilterUser)) {
        filterByUser('Toda la familia', AVATARES['Francisco López']);
    }
}

function renderRealRanking() {
    const rankingContainer = document.getElementById('realRankingList');
    if (!rankingContainer) return;

    const stats = new Map();
    for (const act of fetchedActivities) {
        const name = (act.owner || '').trim();
        if (!name) continue;
        const current = stats.get(name) || { name, count: 0, km: 0 };
        current.count += 1;
        current.km += Number(act.distance || 0);
        stats.set(name, current);
    }

    const ranked = Array.from(stats.values())
        .filter(item => item.count > 0)
        .sort((a, b) => b.km - a.km || b.count - a.count);

    if (ranked.length === 0) {
        rankingContainer.innerHTML = `<p class="text-xs text-slate-500 text-center py-4">Sin actividades registradas en Neon</p>`;
        return;
    }

    const rankColors = ['text-amber-400', 'text-slate-300', 'text-amber-700', 'text-slate-400'];
    const kmColors = ['text-[#FF6A1A]', 'text-[#FF1E8A]', 'text-orange-400', 'text-purple-400'];

    rankingContainer.innerHTML = ranked.map((item, idx) => {
        const avatarUrl = getAvatarForAthlete(item.name);
        return `
            <div class="flex items-center justify-between p-2.5 rounded-xl bg-slate-950/50 border border-slate-800/80">
                <div class="flex items-center space-x-3 min-w-0">
                    <span class="w-6 text-center font-extrabold ${rankColors[idx] || 'text-slate-400'} text-base shrink-0">${idx + 1}º</span>
                    <img src="${avatarUrl}" class="w-9 h-9 rounded-full object-cover shrink-0">
                    <div class="min-w-0">
                        <p class="text-xs font-bold text-slate-200 truncate">${item.name}</p>
                        <p class="text-[10px] text-slate-400">${item.count} ${item.count === 1 ? 'actividad' : 'actividades'}</p>
                    </div>
                </div>
                <span class="font-extrabold ${kmColors[idx] || 'text-[#FF6A1A]'} text-sm shrink-0 ml-2">${item.km.toFixed(1)} km</span>
            </div>
        `;
    }).join('');
}

function triggerFileUpload() {
    document.getElementById('gpxFileInput').click();
}

const LOCKED_UPLOAD_OWNER = 'Francisco López';

function getDeviceUploadOwner() {
    try {
        localStorage.setItem('sportlife_device_owner', LOCKED_UPLOAD_OWNER);
    } catch (e) {}
    return LOCKED_UPLOAD_OWNER;
}

function setDeviceUploadOwner(_memberName) {
    try {
        localStorage.setItem('sportlife_device_owner', LOCKED_UPLOAD_OWNER);
    } catch (e) {}
    syncDeviceUploadOwnerUI();
}

function syncDeviceUploadOwnerUI() {
    const labelEl = document.getElementById('lockedUploadOwnerLabel');
    if (labelEl) {
        labelEl.textContent = LOCKED_UPLOAD_OWNER;
    }
}

function findUserIdByCanonicalName(memberName) {
    const canonical = resolveCanonicalMemberName(memberName);
    const actMatch = fetchedActivities.find(a => resolveCanonicalMemberName(a.owner) === canonical && a.userId);
    if (actMatch?.userId) return actMatch.userId;
    for (const [uid, prof] of profilesById.entries()) {
        const byIdLabel = resolveNameByUserId(uid);
        const profCanonical = resolveCanonicalMemberName(byIdLabel || prof.displayName || '');
        if (profCanonical === canonical) return uid;
    }
    return null;
}

function getActiveUserIdForUpload() {
    return findUserIdByCanonicalName(LOCKED_UPLOAD_OWNER);
}

function isDuplicateActivity(candidate) {
    const normTitle = (candidate.title || '').trim().toLowerCase();
    const candDist = Number(candidate.distance_km || 0);
    const candTime = candidate.start_time ? Date.parse(candidate.start_time) : NaN;

    return fetchedActivities.some(existing => {
        const sameTitle = (existing.title || '').trim().toLowerCase() === normTitle;
        const sameDist = Math.abs(Number(existing.distance || 0) - candDist) < 0.05;
        if (!sameTitle || !sameDist) return false;

        if (!isNaN(candTime) && existing.rawStartTime) {
            const exTime = Date.parse(existing.rawStartTime);
            if (!isNaN(exTime)) {
                return Math.abs(exTime - candTime) < 120000;
            }
        }
        return true;
    });
}

async function uploadRouteToNeon(input) {
    if (isUploadingRoute) {
        showToast('Ya se está procesando una ruta, espera un momento...');
        return;
    }

    const file = input && input.files ? input.files[0] : null;
    if (!file) return;

    const lowerName = file.name.toLowerCase();
    const isFit = lowerName.endsWith('.fit');
    const isGpx = lowerName.endsWith('.gpx');

    if (!isFit && !isGpx) {
        showToast('Formato no soportado. Selecciona un archivo .GPX o .FIT.');
        input.value = '';
        return;
    }

    isUploadingRoute = true;
    showToast(`Procesando ${file.name}...`);
    const reader = new FileReader();

    reader.onload = async (e) => {
        try {
            let parsed;
            try {
                parsed = isFit ? parseFIT(e.target.result) : parseGPX(e.target.result);
            } catch (err) {
                showToast(`Error al leer ${file.name}: ${err.message || 'formato inválido'}`);
                return;
            }

            if (!parsed.coords || parsed.coords.length === 0) {
                showToast(`No se encontraron coordenadas GPS válidas en el archivo ${isFit ? '.FIT' : '.GPX'}.`);
                return;
            }

            const targetOwner = getDeviceUploadOwner();
            const targetUserId = getActiveUserIdForUpload();

            let encodedPolyline = null;
            try {
                if (window.google && google.maps && google.maps.geometry && google.maps.geometry.encoding && parsed.coords.length > 1) {
                    const latLngPath = parsed.coords.map(pt => new google.maps.LatLng(Number(pt.lat), Number(pt.lng)));
                    encodedPolyline = google.maps.geometry.encoding.encodePath(latLngPath);
                }
            } catch (polyErr) {}

            const parsedTs = parsed.startTime ? Date.parse(parsed.startTime) : NaN;
            const safeStartTime = (!isNaN(parsedTs) && parsedTs > 0)
                ? new Date(parsedTs).toISOString()
                : new Date().toISOString();

            const maxAlt = Array.isArray(parsed.altitudes) && parsed.altitudes.length > 0
                ? Math.round(Math.max(...parsed.altitudes.filter(v => typeof v === 'number' && !isNaN(v))))
                : null;

            const newActivity = {
                user_id: targetUserId,
                athlete_name: targetOwner,
                title: parsed.routeName || file.name.replace(/\.[^/.]+$/, ""),
                sport: 'Ciclismo',
                distance_km: Number.isFinite(Number(parsed.distance)) ? Number(parsed.distance) : 0,
                moving_seconds: Number.isFinite(Number(parsed.movingSeconds)) ? Math.round(Number(parsed.movingSeconds)) : 5400,
                total_seconds: Number.isFinite(Number(parsed.totalSeconds)) ? Math.round(Number(parsed.totalSeconds)) : 6300,
                ascent_m: Number.isFinite(Number(parsed.elevation)) ? Math.round(Number(parsed.elevation)) : 0,
                avg_speed_kmh: Number.isFinite(Number(parsed.avgSpeed)) ? Number(parsed.avgSpeed) : 0,
                max_speed_kmh: Number.isFinite(Number(parsed.maxSpeed)) ? Number(parsed.maxSpeed) : 0,
                max_grade_percentage: calculateMaxGrade(parsed.coords, parsed.altitudes),
                start_time: safeStartTime,
                route_polyline: encodedPolyline,
                coords: parsed.coords,
                altitudes: parsed.altitudes
            };

            if (maxAlt !== null && Number.isFinite(maxAlt)) {
                newActivity.max_altitude_m = maxAlt;
            }

            if (parsed.temperature !== undefined && parsed.temperature !== null && parsed.temperature !== '--') {
                newActivity.start_temperature = parsed.temperature;
            }
            if (parsed.totalCalories !== undefined && parsed.totalCalories !== null && Number.isFinite(Number(parsed.totalCalories))) {
                newActivity.total_calories = Math.round(Number(parsed.totalCalories));
            }
            if (parsed.avgHeartRate !== undefined && parsed.avgHeartRate !== null && Number.isFinite(Number(parsed.avgHeartRate))) {
                newActivity.avg_heart_rate = Math.round(Number(parsed.avgHeartRate));
            }
            if (parsed.maxHeartRate !== undefined && parsed.maxHeartRate !== null && Number.isFinite(Number(parsed.maxHeartRate))) {
                newActivity.max_heart_rate = Math.round(Number(parsed.maxHeartRate));
            }

            if (isDuplicateActivity(newActivity)) {
                showToast('Esta ruta ya existe en el muro; no se ha subido duplicada.');
                return;
            }

            const dbRow = {
                title: newActivity.title,
                sport: newActivity.sport,
                distance_km: newActivity.distance_km,
                ascent_m: newActivity.ascent_m,
                avg_speed_kmh: newActivity.avg_speed_kmh,
                max_speed_kmh: newActivity.max_speed_kmh,
                max_grade_percentage: newActivity.max_grade_percentage,
                moving_seconds: newActivity.moving_seconds,
                total_seconds: newActivity.total_seconds,
                start_time: safeStartTime,
                athlete_name: newActivity.athlete_name
            };
            if (targetUserId) dbRow.user_id = targetUserId;
            if (encodedPolyline) dbRow.route_polyline = encodedPolyline;
            if (newActivity.max_altitude_m !== undefined) dbRow.max_altitude_m = newActivity.max_altitude_m;
            if (newActivity.start_temperature !== undefined) dbRow.start_temperature = newActivity.start_temperature;
            if (newActivity.total_calories !== undefined) dbRow.total_calories = newActivity.total_calories;
            if (newActivity.avg_heart_rate !== undefined) dbRow.avg_heart_rate = newActivity.avg_heart_rate;
            if (newActivity.max_heart_rate !== undefined) dbRow.max_heart_rate = newActivity.max_heart_rate;

            const { url: neonUrl } = getNeonConfig();
            if (neonUrl) {
                try {
                    const existingRows = await neonQuery(
                        'SELECT id, title, distance_km, start_time FROM activities WHERE title = $1 LIMIT 5',
                        [dbRow.title]
                    );
                    if (Array.isArray(existingRows) && existingRows.length > 0) {
                        const alreadyInDb = existingRows.some(r =>
                            Math.abs(Number(r.distance_km || 0) - Number(dbRow.distance_km || 0)) < 0.05 &&
                            (!dbRow.start_time || !r.start_time || Math.abs(Date.parse(r.start_time) - Date.parse(dbRow.start_time)) < 120000)
                        );
                        if (alreadyInDb) {
                            showToast('Esta ruta ya está guardada en Neon; se evita duplicarla.');
                            await loadActivitiesFromNeon();
                            return;
                        }
                    }

                    const baseApiUrl = neonUrl.replace(/\/+$/, '');
                    const postResp = await fetch(`${baseApiUrl}/activities`, {
                        method: 'POST',
                        headers: { 'Content-Type': 'application/json' },
                        body: JSON.stringify({
                            ...dbRow,
                            trackpoints: Array.isArray(parsed.trackpoints) ? parsed.trackpoints : []
                        })
                    });
                    if (!postResp.ok) {
                        const errTxt = await postResp.text();
                        throw new Error(`HTTP ${postResp.status}: ${errTxt}`);
                    }
                    const postJson = await postResp.json();
                    const savedPts = Number(postJson.saved_trackpoints || 0);
                    showToast(savedPts > 0
                        ? `¡Ruta y ${savedPts} trackpoints guardados en Neon!`
                        : '¡Ruta guardada en Neon!');
                    await loadActivitiesFromNeon();
                } catch (err) {
                    console.error('Error al insertar en Neon activities:', err, newActivity);
                    const errMsg = (err && (err.message || err.details || err.code)) || 'Error de conexión o esquema en Neon';
                    fetchedActivities.unshift({
                        ...newActivity,
                        id: `local-${Date.now()}`,
                        userId: targetUserId || '',
                        owner: targetOwner,
                        distance: newActivity.distance_km,
                        duration: formatSecondsToHM(newActivity.moving_seconds),
                        elapsed_time: formatSecondsToHM(newActivity.total_seconds),
                        elevation: newActivity.ascent_m,
                        avg_speed: newActivity.avg_speed_kmh,
                        max_speed: newActivity.max_speed_kmh,
                        max_grade: newActivity.max_grade_percentage,
                        temperature: parsed.temperature ?? '--',
                        rawStartTime: newActivity.start_time,
                        date: new Date(newActivity.start_time).toLocaleDateString('es-ES', { day: 'numeric', month: 'short', year: 'numeric' }),
                        route_polyline: null
                    });
                    renderActiveAthletesDropdown();
                    renderRealRanking();
                    renderFilteredFeed();
                    updateKpis();
                    showToast(`No se guardó en Neon (${errMsg}). Solo visible en local.`);
                }
            } else {
                fetchedActivities.unshift({
                    ...newActivity,
                    id: `local-${Date.now()}`,
                    userId: targetUserId || '',
                    owner: targetOwner,
                    distance: newActivity.distance_km,
                    duration: formatSecondsToHM(newActivity.moving_seconds),
                    elapsed_time: formatSecondsToHM(newActivity.total_seconds),
                    elevation: newActivity.ascent_m,
                    avg_speed: newActivity.avg_speed_kmh,
                    max_speed: newActivity.max_speed_kmh,
                    max_grade: newActivity.max_grade_percentage,
                    temperature: parsed.temperature ?? '--',
                    rawStartTime: newActivity.start_time,
                    date: new Date(newActivity.start_time).toLocaleDateString('es-ES', { day: 'numeric', month: 'short', year: 'numeric' }),
                    route_polyline: null
                });
                renderActiveAthletesDropdown();
                renderRealRanking();
                renderFilteredFeed();
                updateKpis();
                showToast('Ruta cargada correctamente.');
            }
        } finally {
            isUploadingRoute = false;
            if (input) input.value = '';
        }
    };

    reader.onerror = () => {
        isUploadingRoute = false;
        if (input) input.value = '';
        showToast('No se pudo leer el archivo seleccionado.');
    };

    if (isFit) {
        reader.readAsArrayBuffer(file);
    } else {
        reader.readAsText(file);
    }
}

function filterByUser(userName, avatarUrl) {
    activeFilterUser = userName;
    document.getElementById('activeUserName').textContent = userName;
    document.getElementById('activeAvatar').src = avatarUrl || getAvatarForAthlete(userName);
    document.getElementById('userDropdown').classList.add('hidden');
    syncAvatarPermissionsUI();
    renderFilteredFeed();
    updateKpis();
}

function renderFilteredFeed() {
    const feed = document.getElementById('activitiesFeed');
    const filtered = activeFilterUser === 'Toda la familia'
        ? fetchedActivities
        : fetchedActivities.filter(a => a.owner.toLowerCase() === activeFilterUser.toLowerCase());

    visibleActivities = filtered;

    if (filtered.length === 0) {
        feed.innerHTML = `<div class="bg-[#12151C] border sl-card-neon p-8 rounded-2xl text-center text-slate-400">No hay actividades para ${activeFilterUser}.</div>`;
        return;
    }

    let html = '';
    filtered.forEach((act, index) => {
        const avatarUrl = getAvatarForAthlete(act.owner, act.userId);
        const safeId = escapeJsSingleQuote(act.id);

        html += `
            <div class="bg-[#12151C]/95 border sl-card-neon hover:border-[#FC5200]/50 transition-all rounded-2xl overflow-hidden shadow-xl p-5 space-y-3 cursor-pointer" onclick="openRouteDetailPageById('${safeId}')">
                <div class="flex items-start justify-between">
                    <div class="flex items-center space-x-3.5">
                        <img src="${avatarUrl}" class="w-11 h-11 rounded-full object-cover ring-2 ring-[#FC5200]">
                        <div>
                            <div class="flex items-center space-x-2">
                                <h3 class="font-bold text-slate-100">${act.owner}</h3>
                                <span class="text-xs bg-[#FC5200]/15 text-[#FF6A1A] px-2 py-0.5 rounded-md font-semibold border border-[#FC5200]/30">${act.sport || 'Ciclismo'}</span>
                            </div>
                            <p class="text-xs text-slate-400 mt-0.5"><i class="fa-regular fa-clock mr-1"></i> ${act.date}</p>
                        </div>
                    </div>
                    <span class="text-xs text-[#FF6A1A] bg-slate-950 px-3 py-1 rounded-xl border border-slate-800 font-semibold flex items-center gap-1.5">
                        Ver Detalles <i class="fa-solid fa-arrow-right text-[10px]"></i>
                    </span>
                </div>
                <div>
                    <h4 class="text-lg font-extrabold text-slate-100 mb-2 hover:text-[#FF5CB0] transition-colors">
                        ${act.title}
                    </h4>
                    <div class="w-full h-72 rounded-xl overflow-hidden border border-slate-800 bg-slate-950 relative flex items-center justify-center text-xs text-slate-500">
                        <div id="thumb-map-${index}" class="w-full h-full pointer-events-none"></div>
                    </div>
                    <div class="grid grid-cols-3 gap-2 bg-slate-950/60 p-3 rounded-xl border border-slate-800/80 text-center mt-3">
                        <div><p class="text-[11px] text-slate-400 uppercase">Distancia</p><p class="text-lg font-extrabold text-slate-100">${act.distance} <span class="text-xs text-slate-400 font-normal">km</span></p></div>
                        <div><p class="text-[11px] text-slate-400 uppercase">Desnivel</p><p class="text-lg font-extrabold text-[#FF6A1A]">+${act.elevation} <span class="text-xs text-slate-400 font-normal">m</span></p></div>
                        <div><p class="text-[11px] text-slate-400 uppercase">Vel. Media</p><p class="text-lg font-extrabold text-slate-100">${act.avg_speed} <span class="text-xs text-slate-400 font-normal">km/h</span></p></div>
                    </div>
                </div>
            </div>`;
    });

    feed.innerHTML = html;

    const drawThumbnails = () => {
        filtered.forEach((act, index) => {
            const container = document.getElementById(`thumb-map-${index}`);
            if (!container) return;

            if (!window.google || !google.maps) {
                container.innerHTML = `<div class="p-4 text-center text-slate-500">Vista previa del mapa de la ruta (${act.distance} km)</div>`;
                return;
            }

            try {
                let routeCoords = [];
                if (act.route_polyline) {
                    routeCoords = decodePolylineSafe(act.route_polyline);
                }
                if (routeCoords.length === 0 && Array.isArray(act.coords) && act.coords.length > 0) {
                    routeCoords = act.coords
                        .map(pt => ({ lat: Number(pt.lat), lng: Number(pt.lng) }))
                        .filter(pt => Number.isFinite(pt.lat) && Number.isFinite(pt.lng));
                }
                if (routeCoords.length < 2) {
                    container.innerHTML = `<div class="p-4 text-center text-slate-500">Sin trazado GPS guardado (${act.distance} km)</div>`;
                    return;
                }

                const miniMap = new google.maps.Map(container, {
                    zoom: 12,
                    center: routeCoords[0],
                    disableDefaultUI: true,
                    draggable: false,
                    zoomControl: false,
                    scrollwheel: false,
                    keyboardShortcuts: false,
                    mapTypeId: 'roadmap'
                });

                const miniPolyline = new google.maps.Polyline({
                    path: routeCoords,
                    strokeColor: '#FC5200',
                    strokeOpacity: 1.0,
                    strokeWeight: 4
                });
                miniPolyline.setMap(miniMap);

                const bounds = new google.maps.LatLngBounds();
                routeCoords.forEach(coord => bounds.extend(coord));
                miniMap.fitBounds(bounds);
            } catch (e) {
                container.innerHTML = `<div class="p-4 text-center text-slate-500">Ruta de ${act.distance} km</div>`;
            }
        });
    };

    setTimeout(() => {
        drawThumbnails();
        if ((!window.google || !google.maps) && typeof window.whenSportLifeMapsReady === 'function') {
            window.whenSportLifeMapsReady(drawThumbnails);
        }
    }, 100);
}

function normalizeTrackpointRow(p) {
    if (!p || typeof p !== 'object') return null;
    const rawEle = p.elevation ?? p.altitude_m ?? p.altitude ?? p.ele ?? null;
    const rawLat = p.latitude ?? p.lat ?? null;
    const rawLng = p.longitude ?? p.lng ?? p.lon ?? null;
    const rawDist = p.distance_from_start ?? p.distance_m ?? p.dist_m ?? null;
    const rawTs = p.timestamp ?? p.recorded_at ?? p.time ?? null;
    const rawSpdKmh = p.speed_kmh ?? null;
    const rawSpd = p.speed ?? p.speed_mps ?? null;
    return {
        ...p,
        latitude: rawLat !== null && rawLat !== undefined && !isNaN(Number(rawLat)) ? Number(rawLat) : null,
        longitude: rawLng !== null && rawLng !== undefined && !isNaN(Number(rawLng)) ? Number(rawLng) : null,
        elevation: rawEle !== null && rawEle !== undefined && !isNaN(Number(rawEle)) ? Number(rawEle) : null,
        distance_from_start: rawDist !== null && rawDist !== undefined && !isNaN(Number(rawDist)) ? Number(rawDist) : null,
        timestamp: rawTs,
        speed_kmh: rawSpdKmh !== null && rawSpdKmh !== undefined && !isNaN(Number(rawSpdKmh)) ? Number(rawSpdKmh) : null,
        speed: rawSpd !== null && rawSpd !== undefined && !isNaN(Number(rawSpd)) ? Number(rawSpd) : null
    };
}

async function fetchTrackpointsForActivity(activityId) {
    if (!activityId) return [];
    const tables = [
        { name: 'trackpoints', orderBy: 'seq ASC, recorded_at ASC' },
        { name: 'activity_trackpoints', orderBy: 'timestamp ASC' }
    ];
    for (const tbl of tables) {
        try {
            const pts = await neonQuery(
                `SELECT * FROM ${tbl.name} WHERE activity_id = $1 ORDER BY ${tbl.orderBy}`,
                [activityId]
            );
            if (Array.isArray(pts) && pts.length > 0) {
                return pts.map(normalizeTrackpointRow).filter(Boolean);
            }
        } catch (error) {
            console.warn(`Error leyendo ${tbl.name} en Neon:`, error);
        }
    }
    return [];
}

function fetchElevationAlongPath(pathCoords) {
    return new Promise((resolve) => {
        if (!window.google || !google.maps || !google.maps.ElevationService || !Array.isArray(pathCoords) || pathCoords.length < 2) {
            resolve([]);
            return;
        }
        const service = new google.maps.ElevationService();
        const samples = Math.min(256, Math.max(25, pathCoords.length));
        const latLngs = pathCoords.map(c => new google.maps.LatLng(Number(c.lat), Number(c.lng)));
        service.getElevationAlongPath({ path: latLngs, samples }, (results, status) => {
            if (status === google.maps.ElevationStatus.OK && Array.isArray(results) && results.length > 0) {
                resolve(results.map((r, i) => ({
                    lat: r.location ? r.location.lat() : pathCoords[Math.min(pathCoords.length - 1, Math.floor(i * pathCoords.length / results.length))].lat,
                    lng: r.location ? r.location.lng() : pathCoords[Math.min(pathCoords.length - 1, Math.floor(i * pathCoords.length / results.length))].lng,
                    elevation: Number.isFinite(Number(r.elevation)) ? Number(Number(r.elevation).toFixed(1)) : 0
                })));
            } else {
                resolve([]);
            }
        });
    });
}

async function persistElevationTrackpointsToNeon(activityId, act, elevSamples) {
    if (!activityId || !Array.isArray(elevSamples) || elevSamples.length < 2) return [];
    const { url } = getNeonConfig();
    const baseMs = act.rawStartTime && !isNaN(Date.parse(act.rawStartTime)) ? Date.parse(act.rawStartTime) : Date.now();
    const totalSecs = Number(act.total_seconds || act.moving_seconds || 0);
    let accM = 0;
    const tps = elevSamples.map((s, idx) => {
        if (idx > 0) {
            accM += haversineDistance(elevSamples[idx - 1].lat, elevSamples[idx - 1].lng, s.lat, s.lng) * 1000;
        }
        const ratio = elevSamples.length > 1 ? idx / (elevSamples.length - 1) : 0;
        return {
            seq: idx,
            latitude: s.lat,
            longitude: s.lng,
            elevation: s.elevation,
            recorded_at: totalSecs > 0 ? new Date(baseMs + ratio * totalSecs * 1000).toISOString() : null,
            distance_from_start: Number(accM.toFixed(2))
        };
    });

    if (url) {
        try {
            const baseApi = url.replace(/\/+$/, '');
            await fetch(`${baseApi}/activities/${encodeURIComponent(activityId)}/trackpoints`, {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify({ replace: true, trackpoints: tps })
            });
        } catch (e) {
            console.warn('No se pudieron persistir trackpoints de elevación en Neon:', e);
        }
    }
    return tps.map(normalizeTrackpointRow).filter(Boolean);
}

function smoothSeriesTriangular(arr, radiusDivisor = 24, minR = 4, maxR = 14) {
    if (!Array.isArray(arr) || arr.length <= 2) return arr.slice();
    const r = Math.min(maxR, Math.max(minR, Math.floor(arr.length / radiusDivisor)));
    return arr.map((_, idx) => {
        const start = Math.max(0, idx - r);
        const end = Math.min(arr.length - 1, idx + r);
        let weightedSum = 0;
        let totalWeight = 0;
        for (let k = start; k <= end; k++) {
            const w = (r + 1) - Math.abs(k - idx);
            weightedSum += arr[k] * w;
            totalWeight += w;
        }
        return weightedSum / totalWeight;
    });
}

function buildAdaptiveElevationProfile(elevations, totalAscentHint = 0) {
    if (!Array.isArray(elevations) || elevations.length === 0) return [];
    const nums = elevations.map(v => Number(v)).filter(v => Number.isFinite(v));
    if (nums.length < 3) return nums.map(v => Number(v.toFixed(1)));

    const minE = Math.min(...nums);
    const maxE = Math.max(...nums);
    const span = maxE - minE;
    const ascent = Number(totalAscentHint || 0);

    // Salida de poco desnivel (< 50 m de subida y rango estrecho): limpia ruido sin forzar 100 m
    if (span < 35 && ascent < 50) {
        const p1 = smoothSeriesTriangular(nums, 4, 24, 90);
        const p2 = smoothSeriesTriangular(p1, 7, 14, 50);
        const smoothed = smoothSeriesTriangular(p2, 12, 8, 25);
        const sorted = [...nums].sort((a, b) => a - b);
        const baseLevel = sorted[Math.floor(sorted.length * 0.2)];
        const deadband = 6.0;
        let anchor = baseLevel + (smoothed[0] - baseLevel) * 0.6;
        const out = [Number(anchor.toFixed(1))];
        for (let i = 1; i < smoothed.length; i++) {
            const target = baseLevel + (smoothed[i] - baseLevel) * 0.6;
            const diff = target - anchor;
            const factor = Math.abs(diff) < deadband ? 0.14 : 0.3;
            anchor = anchor + diff * factor;
            out.push(Number(anchor.toFixed(1)));
        }
        return smoothSeriesTriangular(out, 14, 6, 20).map(v => Number(v.toFixed(1)));
    }

    // Rutas con mayor desnivel o en altitudes de 500 m, 1000 m, 2500 m: conservar relieve real
    if (span < 180 && ascent < 300) {
        const p1 = smoothSeriesTriangular(nums, 18, 6, 20);
        return smoothSeriesTriangular(p1, 28, 4, 12).map(v => Number(v.toFixed(1)));
    }

    return smoothSeriesTriangular(nums, 40, 2, 8).map(v => Number(v.toFixed(1)));
}

function computeElevationAxisBounds(rawElevations, plotElevations, totalAscentHint = 0) {
    const rawMin = Math.min(...rawElevations);
    const rawMax = Math.max(...rawElevations);
    const plotMin = Math.min(...plotElevations);
    const plotMax = Math.max(...plotElevations);
    const realSpan = Math.max(rawMax - rawMin, plotMax - plotMin);
    const ascent = Number(totalAscentHint || 0);

    // Salida de poco desnivel (< 50 m): rango proporcional comedido, nunca 100 m artificiales
    if (realSpan < 35 && ascent < 50) {
        const desiredSpan = Math.max(15, Math.min(35, Math.ceil((realSpan * 2.2) / 5) * 5));
        let yMin = Math.floor((plotMin - desiredSpan * 0.25) / 5) * 5;
        if (rawMin >= 0 && yMin < 0) yMin = 0;
        let yMax = Math.ceil((plotMax + desiredSpan * 0.65) / 5) * 5;
        if (yMax - yMin < desiredSpan) {
            yMax = yMin + desiredSpan;
        }
        return { yMin, yMax, span: yMax - yMin };
    }

    // Altitud o desnivel mayor (500 m, 1000 m, 2500 m): situar el relieve a su altitud real
    // con un techo superior amplio para que el perfil quede holgado y legible
    const step = realSpan > 800 ? 100 : (realSpan > 250 ? 50 : (realSpan > 80 ? 20 : 10));
    const lowMargin = Math.max(step, realSpan * 0.15);
    const highMargin = Math.max(step * 1.5, realSpan * 0.45);
    let yMin = Math.floor((Math.min(rawMin, plotMin) - lowMargin) / step) * step;
    if (rawMin >= 0 && yMin < 0) yMin = 0;
    let yMax = Math.ceil((Math.max(rawMax, plotMax) + highMargin) / step) * step;
    if (yMax <= yMin) yMax = yMin + step * 2;
    return { yMin, yMax, span: yMax - yMin };
}

async function openRouteDetailPageById(activityId) {
    const targetId = String(activityId);
    const act = fetchedActivities.find(a => String(a.id) === targetId)
        || visibleActivities.find(a => String(a.id) === targetId);

    if (!act) {
        showToast('No se encontró la actividad seleccionada.');
        return;
    }
    window.__currentDetailActivity = act;
    lastDetailTrackpoints = [];

    document.getElementById('detailTitle').textContent = act.title;
    document.getElementById('detailSubtitle').textContent = `${act.owner} · ${act.date}`;
    document.getElementById('detailDistance').textContent = act.distance + ' km';
    document.getElementById('detailElevation').textContent = '+' + act.elevation + ' m';
    document.getElementById('detailSpeed').textContent = act.avg_speed + ' km/h';
    document.getElementById('detailMaxSpeed').textContent = (act.max_speed || 0) + ' km/h';
    document.getElementById('detailDuration').textContent = act.duration;
    document.getElementById('detailElapsedTime').textContent = act.elapsed_time;
    document.getElementById('detailMaxGrade').textContent = (act.max_grade || 0) + ' %';
    document.getElementById('detailTemperature').textContent = (act.temperature !== undefined && act.temperature !== null && act.temperature !== '--' ? act.temperature + ' °C' : '--');
    const calEl = document.getElementById('detailCalories');
    if (calEl) calEl.textContent = (act.calories !== null && act.calories !== undefined) ? `${act.calories} kcal` : '--';
    const avgHrEl = document.getElementById('detailAvgHr');
    if (avgHrEl) avgHrEl.textContent = (act.avg_hr !== null && act.avg_hr !== undefined) ? `${act.avg_hr} ppm` : '--';
    const maxHrEl = document.getElementById('detailMaxHr');
    if (maxHrEl) maxHrEl.textContent = (act.max_hr !== null && act.max_hr !== undefined) ? `${act.max_hr} ppm` : '--';

    document.getElementById('routeDetailPage').classList.remove('hidden');

    setTimeout(async () => {
        const mapContainer = document.getElementById('googleDetailMap');

        const extractRouteCoords = () => {
            let coordsOut = [];
            if (act.route_polyline) {
                coordsOut = decodePolylineSafe(act.route_polyline);
            }
            if (coordsOut.length === 0 && Array.isArray(act.coords) && act.coords.length > 0) {
                coordsOut = act.coords.map(pt => {
                    if (typeof pt === 'object' && pt.lat !== undefined && pt.lng !== undefined) {
                        return { lat: Number(pt.lat), lng: Number(pt.lng) };
                    }
                    if (Array.isArray(pt) && pt.length >= 2) {
                        return { lat: Number(pt[0]), lng: Number(pt[1]) };
                    }
                    return null;
                }).filter(pt => pt && Number.isFinite(pt.lat) && Number.isFinite(pt.lng));
            }
            if (coordsOut.length === 0 && lastDetailTrackpoints.length > 0) {
                coordsOut = lastDetailTrackpoints
                    .filter(p => Number.isFinite(p.latitude) && Number.isFinite(p.longitude))
                    .map(p => ({ lat: p.latitude, lng: p.longitude }));
            }
            return coordsOut;
        };

        const renderRouteFallbackCanvas = (isAuthOrQuotaIssue) => {
            const coords = extractRouteCoords();
            const hasSavedKey = (() => {
                try {
                    const k = (localStorage.getItem('sportlife_maps_key') || '').trim();
                    return Boolean(k && k !== 'TU_CLAVE_DE_GOOGLE_MAPS');
                } catch (e) {
                    return false;
                }
            })();
            const reasonText = isAuthOrQuotaIssue
                ? 'Google Maps rechazó la clave o alcanzó su cuota en este dominio.'
                : (hasSavedKey
                    ? 'Cargando o esperando respuesta de Google Maps...'
                    : 'No hay clave de Google Maps configurada en este navegador (usa ?maps_key=TU_CLAVE o setSportLifeMapsKey("TU_CLAVE")).');

            mapContainer.innerHTML = `
                <div class="w-full h-full flex flex-col items-center justify-center p-6 bg-slate-950 relative">
                    <canvas id="detailRouteFallbackCanvas" class="w-full max-w-4xl h-[440px] rounded-xl border border-slate-800 bg-[#0b1120]"></canvas>
                    <p class="mt-3 text-xs text-slate-400 text-center max-w-2xl">${reasonText}</p>
                </div>
            `;
            const canvas = document.getElementById('detailRouteFallbackCanvas');
            if (!canvas || coords.length < 2) return;
            const rect = canvas.getBoundingClientRect();
            canvas.width = Math.max(400, Math.floor(rect.width || 800));
            canvas.height = Math.max(260, Math.floor(rect.height || 440));
            const g = canvas.getContext('2d');
            g.clearRect(0, 0, canvas.width, canvas.height);

            const lats = coords.map(c => c.lat);
            const lngs = coords.map(c => c.lng);
            const minLat = Math.min(...lats), maxLat = Math.max(...lats);
            const minLng = Math.min(...lngs), maxLng = Math.max(...lngs);
            const pad = 42;
            const spanLat = Math.max(maxLat - minLat, 0.0005);
            const spanLng = Math.max(maxLng - minLng, 0.0005);
            const scale = Math.min((canvas.width - pad * 2) / spanLng, (canvas.height - pad * 2) / spanLat);
            const drawW = spanLng * scale;
            const drawH = spanLat * scale;
            const offX = (canvas.width - drawW) / 2;
            const offY = (canvas.height - drawH) / 2;

            const toXY = (pt) => ({
                x: offX + (pt.lng - minLng) * scale,
                y: offY + drawH - (pt.lat - minLat) * scale
            });

            g.beginPath();
            coords.forEach((pt, idx) => {
                const xy = toXY(pt);
                if (idx === 0) g.moveTo(xy.x, xy.y);
                else g.lineTo(xy.x, xy.y);
            });
            g.strokeStyle = '#84cc16';
            g.lineWidth = 4;
            g.lineJoin = 'round';
            g.lineCap = 'round';
            g.stroke();

            const startXY = toXY(coords[0]);
            const endXY = toXY(coords[coords.length - 1]);
            g.fillStyle = '#10b981';
            g.beginPath(); g.arc(startXY.x, startXY.y, 6, 0, Math.PI * 2); g.fill();
            g.fillStyle = '#f97316';
            g.beginPath(); g.arc(endXY.x, endXY.y, 6, 0, Math.PI * 2); g.fill();
        };

        window.__renderLastDetailRouteFallback = renderRouteFallbackCanvas;

        if (!window.google || !google.maps || window.__sportLifeMapsAuthFailed) {
            renderRouteFallbackCanvas(Boolean(window.__sportLifeMapsAuthFailed));
            if (!window.__sportLifeMapsAuthFailed && typeof window.whenSportLifeMapsReady === 'function') {
                window.whenSportLifeMapsReady(() => {
                    if (document.getElementById('routeDetailPage') && !document.getElementById('routeDetailPage').classList.contains('hidden')) {
                        openRouteDetailPageById(act.id);
                    }
                });
            }
        } else {
            try {
                const routeCoords = extractRouteCoords();
                if (routeCoords.length < 2) {
                    mapContainer.innerHTML = `<div class="p-6 text-center text-slate-400">Esta actividad no tiene coordenadas GPS guardadas en Neon.</div>`;
                } else {
                    const mapOptions = {
                        zoom: 13,
                        center: routeCoords[0],
                        mapTypeId: 'roadmap'
                    };

                    googleMapInstance = new google.maps.Map(mapContainer, mapOptions);

                    if (googlePolylineInstance) {
                        googlePolylineInstance.setMap(null);
                    }

                    googlePolylineInstance = new google.maps.Polyline({
                        path: routeCoords,
                        geodesic: true,
                        strokeColor: '#FC5200',
                        strokeOpacity: 0.9,
                        strokeWeight: 5
                    });

                    googlePolylineInstance.setMap(googleMapInstance);

                    const bounds = new google.maps.LatLngBounds();
                    routeCoords.forEach(coord => bounds.extend(coord));
                    googleMapInstance.fitBounds(bounds);
                }
            } catch (e) {
                renderRouteFallbackCanvas(true);
            }
        }

        const ctx = document.getElementById('detailElevationChart').getContext('2d');
        if (detailChartInstance) {
            detailChartInstance.destroy();
            detailChartInstance = null;
        }
        if (detailSpeedChartInstance) {
            detailSpeedChartInstance.destroy();
            detailSpeedChartInstance = null;
        }
        const avgBadge = document.getElementById('detailSpeedChartAvgBadge');
        if (avgBadge) avgBadge.textContent = '';

        const points = await fetchTrackpointsForActivity(act.id);
        lastDetailTrackpoints = Array.isArray(points) ? points : [];
        const validPoints = points.filter(p =>
            p.elevation !== null &&
            p.elevation !== undefined &&
            !isNaN(Number(p.elevation))
        );

        if (validPoints.length > 0) {
            let accDistKm = 0;
            const labels = [];
            const elevations = [];

            validPoints.forEach((pt, i) => {
                if (
                    pt.distance_from_start !== null &&
                    pt.distance_from_start !== undefined &&
                    !isNaN(Number(pt.distance_from_start))
                ) {
                    accDistKm = Number(pt.distance_from_start) / 1000;
                } else if (
                    i > 0 &&
                    validPoints[i - 1].latitude !== null &&
                    validPoints[i - 1].latitude !== undefined &&
                    pt.latitude !== null &&
                    pt.latitude !== undefined
                ) {
                    accDistKm += haversineDistance(
                        Number(validPoints[i - 1].latitude),
                        Number(validPoints[i - 1].longitude),
                        Number(pt.latitude),
                        Number(pt.longitude)
                    );
                }
                labels.push(`${accDistKm.toFixed(2)} km`);
                elevations.push(Number(pt.elevation));
            });

            const plotElevations = buildAdaptiveElevationProfile(elevations, act.elevation);
            const { yMin, yMax, span: effectiveSpan } = computeElevationAxisBounds(elevations, plotElevations, act.elevation);
            const isMountainOrHigh = effectiveSpan > 50 || Number(act.elevation || 0) >= 50;

            detailChartInstance = new Chart(ctx, {
                type: 'line',
                data: {
                    labels,
                    datasets: [{
                        label: 'Altitud (m)',
                        data: plotElevations,
                        borderColor: '#FC5200',
                        backgroundColor: 'rgba(252, 82, 0, 0.20)',
                        fill: true,
                        tension: isMountainOrHigh ? 0.3 : 0.22,
                        pointRadius: 0
                    }]
                },
                options: {
                    responsive: true,
                    maintainAspectRatio: false,
                    plugins: { legend: { display: false } },
                    scales: {
                        x: { ticks: { color: '#94a3b8', maxTicksLimit: 8 }, grid: { color: '#1e293b' } },
                        y: {
                            min: Number(yMin),
                            max: Number(yMax),
                            suggestedMin: Number(yMin),
                            suggestedMax: Number(yMax),
                            ticks: {
                                color: '#94a3b8',
                                maxTicksLimit: 6,
                                callback: function(val) {
                                    const num = Number(val);
                                    if (effectiveSpan > 20) return `${Math.round(num)} m`;
                                    return `${num.toFixed(1)} m`;
                                }
                            },
                            grid: { color: '#1e293b' }
                        }
                    }
                }
            });

            const speedCanvas = document.getElementById('detailSpeedChart');
            if (speedCanvas) {
                const speedCtx = speedCanvas.getContext('2d');
                const rawSpeeds = [];

                validPoints.forEach((pt, i) => {
                    let spd = null;
                    if (pt.speed_kmh !== null && pt.speed_kmh !== undefined && !isNaN(Number(pt.speed_kmh))) {
                        spd = Number(pt.speed_kmh);
                    } else if (pt.speed !== null && pt.speed !== undefined && !isNaN(Number(pt.speed))) {
                        const val = Number(pt.speed);
                        spd = (act.avg_speed > 0 && val < act.avg_speed * 0.45) ? val * 3.6 : val;
                    } else if (i > 0) {
                        const prev = validPoints[i - 1];
                        const t1 = prev.timestamp ? Date.parse(prev.timestamp) : NaN;
                        const t2 = pt.timestamp ? Date.parse(pt.timestamp) : NaN;
                        if (!isNaN(t1) && !isNaN(t2) && t2 > t1) {
                            const dtHours = (t2 - t1) / 3600000;
                            let dKm = 0;
                            if (
                                pt.distance_from_start !== null && pt.distance_from_start !== undefined &&
                                prev.distance_from_start !== null && prev.distance_from_start !== undefined
                            ) {
                                dKm = Math.max(0, (Number(pt.distance_from_start) - Number(prev.distance_from_start)) / 1000);
                            } else if (
                                prev.latitude !== null && prev.longitude !== null &&
                                pt.latitude !== null && pt.longitude !== null
                            ) {
                                dKm = haversineDistance(
                                    Number(prev.latitude), Number(prev.longitude),
                                    Number(pt.latitude), Number(pt.longitude)
                                );
                            }
                            const calcSpd = dKm / dtHours;
                            spd = (calcSpd >= 0 && calcSpd <= 110) ? calcSpd : (rawSpeeds[i - 1] || 0);
                        } else {
                            spd = rawSpeeds[i - 1] || 0;
                        }
                    } else {
                        spd = 0;
                    }
                    rawSpeeds.push(Math.max(0, Math.min(110, Number(spd || 0))));
                });

                const p1 = smoothSeriesTriangular(rawSpeeds, 22, 8, 18);
                const p2 = smoothSeriesTriangular(p1, 26, 7, 15);
                const smoothSpeeds = smoothSeriesTriangular(p2, 32, 5, 12).map(v => Number(v.toFixed(1)));

                const maxPlotSpeed = Math.max(...smoothSpeeds, 10);
                const ySpeedMax = Math.ceil(maxPlotSpeed / 5) * 5 + 5;
                const avgLineValue = Number(act.avg_speed || 0);

                if (avgBadge && avgLineValue > 0) {
                    avgBadge.textContent = `Media: ${avgLineValue.toFixed(1)} km/h`;
                }

                const speedDatasets = [{
                    label: 'Velocidad (km/h)',
                    data: smoothSpeeds,
                    borderColor: '#FF1E8A',
                    backgroundColor: 'rgba(255, 30, 138, 0.18)',
                    fill: true,
                    tension: 0.5,
                    pointRadius: 0
                }];

                if (avgLineValue > 0) {
                    speedDatasets.push({
                        label: `Media (${avgLineValue.toFixed(1)} km/h)`,
                        data: smoothSpeeds.map(() => avgLineValue),
                        borderColor: '#f97316',
                        borderWidth: 1.5,
                        borderDash: [6, 4],
                        fill: false,
                        pointRadius: 0
                    });
                }

                detailSpeedChartInstance = new Chart(speedCtx, {
                    type: 'line',
                    data: {
                        labels,
                        datasets: speedDatasets
                    },
                    options: {
                        responsive: true,
                        maintainAspectRatio: false,
                        interaction: {
                            mode: 'index',
                            intersect: false
                        },
                        plugins: {
                            legend: {
                                display: avgLineValue > 0,
                                labels: { color: '#94a3b8', boxWidth: 14, font: { size: 11 } }
                            },
                            tooltip: {
                                callbacks: {
                                    label: function(context) {
                                        return `${context.dataset.label}: ${Number(context.parsed.y).toFixed(1)} km/h`;
                                    }
                                }
                            }
                        },
                        scales: {
                            x: { ticks: { color: '#94a3b8', maxTicksLimit: 8 }, grid: { color: '#1e293b' } },
                            y: {
                                min: 0,
                                max: ySpeedMax,
                                ticks: {
                                    color: '#94a3b8',
                                    maxTicksLimit: 6,
                                    callback: function(val) {
                                        return `${Math.round(Number(val))} km/h`;
                                    }
                                },
                                grid: { color: '#1e293b' }
                            }
                        }
                    }
                });
            }
        } else {
            const routePathForElev = extractRouteCoords();
            const elevSamples = (routePathForElev.length >= 2 && Number(act.distance || 0) > 0.1)
                ? await fetchElevationAlongPath(routePathForElev)
                : [];

            if (elevSamples.length >= 2) {
                const savedPts = await persistElevationTrackpointsToNeon(act.id, act, elevSamples);
                lastDetailTrackpoints = savedPts;
                let accKm = 0;
                const eLabels = [];
                const rawEVals = [];
                savedPts.forEach((pt, idx) => {
                    if (idx > 0) {
                        accKm += haversineDistance(savedPts[idx - 1].latitude, savedPts[idx - 1].longitude, pt.latitude, pt.longitude);
                    }
                    eLabels.push(`${accKm.toFixed(2)} km`);
                    rawEVals.push(Number(pt.elevation));
                });
                const eVals = buildAdaptiveElevationProfile(rawEVals, act.elevation);
                const { yMin: eMin, yMax: eMax } = computeElevationAxisBounds(rawEVals, eVals, act.elevation);
                detailChartInstance = new Chart(ctx, {
                    type: 'line',
                    data: {
                        labels: eLabels,
                        datasets: [{
                            label: 'Altitud (m)',
                            data: eVals,
                            borderColor: '#FC5200',
                            backgroundColor: 'rgba(252, 82, 0, 0.20)',
                            fill: true,
                            tension: 0.25,
                            pointRadius: 0
                        }]
                    },
                    options: {
                        responsive: true,
                        maintainAspectRatio: false,
                        plugins: { legend: { display: false } },
                        scales: {
                            x: { ticks: { color: '#94a3b8', maxTicksLimit: 8 }, grid: { color: '#1e293b' } },
                            y: {
                                min: Number(eMin),
                                max: Number(eMax),
                                ticks: { color: '#94a3b8', maxTicksLimit: 6, callback: v => `${Math.round(Number(v))} m` },
                                grid: { color: '#1e293b' }
                            }
                        }
                    }
                });
                showToast(`Altimetría obtenida y guardada en Neon (${savedPts.length} puntos).`);
            }

            const splits = Array.isArray(act.splits) ? act.splits : [];
            if (splits.length > 0) {
                const splitLabels = [];
                const splitSpeeds = [];
                splits.forEach((sp, idx) => {
                    const kmNum = Number(sp.km ?? sp.split ?? (idx + 1));
                    const distKm = Number(sp.distance_km ?? sp.distance ?? 1);
                    const secs = Number(sp.seconds ?? sp.duration_seconds ?? sp.moving_seconds ?? sp.time_seconds ?? 0);
                    let spd = Number(sp.speed_kmh ?? sp.avg_speed_kmh ?? 0);
                    if (spd <= 0 && secs > 0 && distKm > 0) {
                        spd = distKm / (secs / 3600);
                    }
                    if (spd > 0) {
                        splitLabels.push(`Km ${kmNum}`);
                        splitSpeeds.push(Number(spd.toFixed(1)));
                    }
                });

                if (splitSpeeds.length > 0) {
                    const speedCanvas = document.getElementById('detailSpeedChart');
                    if (speedCanvas) {
                        const speedCtx = speedCanvas.getContext('2d');
                        const avgLineValue = Number(act.avg_speed || 0);
                        if (avgBadge && avgLineValue > 0) {
                            avgBadge.textContent = `Media: ${avgLineValue.toFixed(1)} km/h (parciales reales)`;
                        }
                        const ySpeedMax = Math.ceil(Math.max(...splitSpeeds, avgLineValue, 10) / 5) * 5 + 5;
                        const datasets = [{
                            label: 'Velocidad por parcial (km/h)',
                            data: splitSpeeds,
                            borderColor: '#FF1E8A',
                            backgroundColor: 'rgba(255, 30, 138, 0.22)',
                            fill: true,
                            tension: 0.3,
                            pointRadius: 4,
                            pointBackgroundColor: '#FF1E8A'
                        }];
                        if (avgLineValue > 0) {
                            datasets.push({
                                label: `Media (${avgLineValue.toFixed(1)} km/h)`,
                                data: splitSpeeds.map(() => avgLineValue),
                                borderColor: '#f97316',
                                borderWidth: 1.5,
                                borderDash: [6, 4],
                                fill: false,
                                pointRadius: 0
                            });
                        }
                        detailSpeedChartInstance = new Chart(speedCtx, {
                            type: 'line',
                            data: { labels: splitLabels, datasets },
                            options: {
                                responsive: true,
                                maintainAspectRatio: false,
                                plugins: {
                                    legend: { display: true, labels: { color: '#94a3b8', boxWidth: 14, font: { size: 11 } } }
                                },
                                scales: {
                                    x: { ticks: { color: '#94a3b8' }, grid: { color: '#1e293b' } },
                                    y: {
                                        min: 0,
                                        max: ySpeedMax,
                                        ticks: { color: '#94a3b8', callback: v => `${Math.round(Number(v))} km/h` },
                                        grid: { color: '#1e293b' }
                                    }
                                }
                            }
                        });
                    }
                    showToast('Velocidad cargada desde parciales reales; esta actividad antigua no tiene trackpoints de altitud en Neon.');
                } else {
                    showToast('Esta actividad no tiene trackpoints guardados en Neon.');
                }
            } else {
                showToast('Esta actividad no tiene trackpoints guardados en Neon.');
            }
        }
    }, 250);
}

function openRouteDetailPageByIndex(index) {
    const act = visibleActivities[index];
    if (!act) {
        showToast('No se encontró la actividad seleccionada.');
        return;
    }
    openRouteDetailPageById(act.id);
}

function getExportPointsForActivity(act) {
    if (Array.isArray(lastDetailTrackpoints) && lastDetailTrackpoints.length > 0) {
        const pts = lastDetailTrackpoints
            .map(p => ({
                lat: Number(p.latitude),
                lng: Number(p.longitude),
                ele: (p.elevation !== null && p.elevation !== undefined && !isNaN(Number(p.elevation))) ? Number(p.elevation) : null,
                time: p.timestamp ? new Date(p.timestamp) : null,
                distM: (p.distance_from_start !== null && p.distance_from_start !== undefined && !isNaN(Number(p.distance_from_start))) ? Number(p.distance_from_start) : null,
                speedMs: (p.speed !== null && p.speed !== undefined && !isNaN(Number(p.speed))) ? Number(p.speed) : null
            }))
            .filter(p => Number.isFinite(p.lat) && Number.isFinite(p.lng) && Math.abs(p.lat) <= 90 && Math.abs(p.lng) <= 180);
        if (pts.length > 0) return pts;
    }

    let coordsOut = [];
    if (act.route_polyline) {
        coordsOut = decodePolylineSafe(act.route_polyline);
    }
    if (coordsOut.length === 0 && Array.isArray(act.coords) && act.coords.length > 0) {
        coordsOut = act.coords.map(pt => ({ lat: Number(pt.lat), lng: Number(pt.lng) }));
    }

    const baseMs = act.rawStartTime && !isNaN(Date.parse(act.rawStartTime))
        ? Date.parse(act.rawStartTime)
        : Date.now();
    const totalSecs = Number(act.total_seconds || act.moving_seconds || 0);

    return coordsOut
        .filter(c => Number.isFinite(c.lat) && Number.isFinite(c.lng))
        .map((c, idx, arr) => {
            const ratio = arr.length > 1 ? idx / (arr.length - 1) : 0;
            const ele = Array.isArray(act.altitudes) && act.altitudes[idx] !== undefined && !isNaN(Number(act.altitudes[idx]))
                ? Number(act.altitudes[idx])
                : null;
            return {
                lat: c.lat,
                lng: c.lng,
                ele,
                time: totalSecs > 0 ? new Date(baseMs + ratio * totalSecs * 1000) : null,
                distM: null,
                speedMs: null
            };
        });
}

function downloadCurrentRouteGPX() {
    const act = window.__currentDetailActivity;
    if (!act) {
        showToast('Abre primero una actividad para exportar.');
        return;
    }
    const points = getExportPointsForActivity(act);
    if (!points.length) {
        showToast('Esta ruta no tiene coordenadas GPS para exportar.');
        return;
    }

    const lines = [
        '<?xml version="1.0" encoding="UTF-8"?>',
        '<gpx version="1.1" creator="Sport & Life" xmlns="http://www.topografix.com/GPX/1/1">',
        '  <trk>',
        `    <name>${escapeXml(act.title || 'Ruta')}</name>`,
        `    <type>${escapeXml(act.sport || 'Cycling')}</type>`,
        '    <trkseg>'
    ];

    for (const p of points) {
        lines.push(`      <trkpt lat="${p.lat}" lon="${p.lng}">`);
        if (p.ele !== null && Number.isFinite(p.ele)) {
            lines.push(`        <ele>${p.ele}</ele>`);
        }
        if (p.time instanceof Date && !isNaN(p.time.getTime())) {
            lines.push(`        <time>${p.time.toISOString()}</time>`);
        }
        lines.push('      </trkpt>');
    }

    lines.push('    </trkseg>', '  </trk>', '</gpx>');
    const blob = new Blob([lines.join('\n')], { type: 'application/gpx+xml;charset=utf-8' });
    triggerBlobDownload(blob, `${slugifyFilename(act.title)}.gpx`);
    showToast(`GPX exportado (${points.length} puntos).`);
}

function downloadCurrentRouteFIT() {
    const act = window.__currentDetailActivity;
    if (!act) {
        showToast('Abre primero una actividad para exportar.');
        return;
    }
    const points = getExportPointsForActivity(act);
    if (!points.length) {
        showToast('Esta ruta no tiene coordenadas GPS para exportar.');
        return;
    }
    const fitBytes = buildFitUint8Array(act, points);
    const blob = new Blob([fitBytes], { type: 'application/octet-stream' });
    triggerBlobDownload(blob, `${slugifyFilename(act.title)}.fit`);
    showToast(`FIT exportado (${points.length} puntos).`);
}

function closeRouteDetailPage() {
    document.getElementById('routeDetailPage').classList.add('hidden');
    clearActivityIdFromUrl();
}

function openAvatarModal(memberName, imgId) {
    const canonical = resolveCanonicalMemberName(memberName);
    if (!canEditMemberAvatar(canonical)) {
        showToast('Selecciona tu perfil en la barra superior para cambiar tu avatar.');
        return;
    }
    currentAvatarImgId = imgId;
    currentAvatarMemberName = canonical;
    document.getElementById('avatarModalTitle').innerHTML = `<i class="fa-solid fa-camera text-[#FF6A1A]"></i> Cambiar Avatar de ${canonical}`;
    document.getElementById('newAvatarUrlInput').value = AVATARES[canonical] || document.getElementById(imgId).src;
    const fileInput = document.getElementById('newAvatarFileInput');
    if (fileInput) fileInput.value = '';
    const statusEl = document.getElementById('avatarFileStatus');
    if (statusEl) statusEl.textContent = 'Se guarda localmente en este navegador para tu perfil activo.';
    document.getElementById('avatarModal').classList.remove('hidden');
}

function closeAvatarModal() {
    document.getElementById('avatarModal').classList.add('hidden');
    currentAvatarImgId = null;
    currentAvatarMemberName = null;
}

function handleAvatarFileChange(input) {
    const file = input && input.files && input.files[0];
    const statusEl = document.getElementById('avatarFileStatus');
    if (!file) return;

    if (!file.type || !file.type.startsWith('image/')) {
        if (statusEl) statusEl.textContent = 'Selecciona un archivo de imagen válido.';
        return;
    }

    if (file.size > 2 * 1024 * 1024) {
        if (statusEl) statusEl.textContent = 'La imagen supera los 2 MB; elige una más ligera o usa una URL.';
        return;
    }

    const reader = new FileReader();
    reader.onload = (ev) => {
        const dataUrl = String(ev.target.result || '');
        if (!dataUrl) return;
        document.getElementById('newAvatarUrlInput').value = dataUrl;
        if (statusEl) statusEl.textContent = `Imagen lista: ${file.name}`;
    };
    reader.readAsDataURL(file);
}

function findProfileIdForMember(memberName) {
    const canonical = resolveCanonicalMemberName(memberName);
    for (const [uid, prof] of profilesById.entries()) {
        const byIdLabel = resolveNameByUserId(uid);
        const profCanonical = resolveCanonicalMemberName(byIdLabel || prof.displayName || '');
        if (profCanonical === canonical) return uid;
    }
    const actMatch = fetchedActivities.find(a => resolveCanonicalMemberName(a.owner) === canonical && a.userId);
    return actMatch ? actMatch.userId : null;
}

async function persistAvatarForMember(memberName, urlOrData) {
    const canonical = resolveCanonicalMemberName(memberName);
    if (!canonical) return;
    AVATARES[canonical] = urlOrData;
    neonAvatarsByMember[canonical] = urlOrData;

    const uid = findProfileIdForMember(canonical);
    if (uid && profilesById.has(uid)) {
        profilesById.get(uid).avatarUrl = urlOrData;
    }
    const { url: neonUrl } = getNeonConfig();
    if (neonUrl && uid) {
        try {
            await neonQuery('UPDATE profiles SET avatar_url = $1 WHERE id = $2', [urlOrData, uid]);
        } catch (e) {
            console.warn('No se pudo actualizar avatar_url en Neon:', e);
        }
    }
    syncAllAvatarsAcrossUI();
}

async function resetCurrentAvatar() {
    if (!currentAvatarMemberName) return;
    const canonical = resolveCanonicalMemberName(currentAvatarMemberName);
    await loadActivitiesFromNeon();
    const restoredSrc = getAvatarForAthlete(canonical);
    document.getElementById('newAvatarUrlInput').value = restoredSrc;
    closeAvatarModal();
    showToast('Avatar sincronizado desde Neon.');
}

function saveNewAvatar() {
    const newUrl = document.getElementById('newAvatarUrlInput').value.trim();
    if (newUrl && currentAvatarMemberName) {
        persistAvatarForMember(currentAvatarMemberName, newUrl);
        closeAvatarModal();
        showToast('¡Avatar actualizado con éxito!');
    }
}

function verifyPin() {
    const inputVal = document.getElementById('singlePinInput').value;
    if (inputVal === CORRECT_PIN) {
        sessionStorage.setItem('sportlife_unlocked', 'true');
        document.getElementById('pinLockScreen').classList.add('hidden');
        initCharts();
    } else {
        document.getElementById('pinError').classList.remove('hidden');
        document.getElementById('singlePinInput').value = '';
        document.getElementById('singlePinInput').focus();
    }
}

function handlePinKeydown(event) {
    document.getElementById('pinError').classList.add('hidden');
    if (event.key === 'Enter') {
        verifyPin();
    }
}

function showToast(message) {
    const toast = document.getElementById('toastNotification');
    document.getElementById('toastMessage').textContent = message;
    toast.classList.remove('translate-y-20', 'opacity-0');
    setTimeout(() => toast.classList.add('translate-y-20', 'opacity-0'), 3000);
}

function switchTab(tabId) {
    document.querySelectorAll('.tab-content').forEach(el => el.classList.add('hidden'));
    document.querySelectorAll('.nav-btn').forEach(btn => {
        btn.classList.remove('bg-lime-500', 'text-slate-950', 'shadow-md');
        btn.classList.add('text-slate-400');
    });
    document.getElementById('section-' + tabId).classList.remove('hidden');
    const activeNav = document.getElementById('nav-' + tabId);
    if (activeNav) {
        activeNav.classList.add('bg-lime-500', 'text-slate-950', 'shadow-md');
        activeNav.classList.remove('text-slate-400');
    }
}

function toggleUserDropdown() {
    document.getElementById('userDropdown').classList.toggle('hidden');
}

function initCharts() {
    const ctx1 = document.getElementById('chart-km-monthly')?.getContext('2d');
    if (ctx1) {
        new Chart(ctx1, {
            type: 'bar',
            data: {
                labels: ['Junio', 'Julio', 'Agosto', 'Septiembre', 'Octubre'],
                datasets: [
                    { label: 'Francisco López', data: [210, 320, 280, 390, 428], backgroundColor: '#FC5200' },
                    { label: 'Ana María Gil', data: [150, 190, 210, 250, 280], backgroundColor: '#FF1E8A' },
                    { label: 'Marina López', data: [80, 110, 95, 140, 160], backgroundColor: '#f97316' },
                    { label: 'Philipp Singer', data: [60, 90, 80, 100, 120], backgroundColor: '#a855f7' }
                ]
            },
            options: {
                responsive: true,
                maintainAspectRatio: false,
                plugins: { legend: { labels: { color: '#94a3b8' } } },
                scales: {
                    x: { ticks: { color: '#94a3b8' }, grid: { color: '#1e293b' } },
                    y: { ticks: { color: '#94a3b8' }, grid: { color: '#1e293b' } }
                }
            }
        });
    }

    const ctx2 = document.getElementById('chart-elevation-pie')?.getContext('2d');
    if (ctx2) {
        new Chart(ctx2, {
            type: 'doughnut',
            data: {
                labels: ['Francisco López', 'Ana María Gil', 'Marina López', 'Philipp Singer'],
                datasets: [{ data: [4920, 3100, 1800, 1200], backgroundColor: ['#84cc16', '#06b6d4', '#f97316', '#a855f7'] }]
            },
            options: {
                responsive: true,
                maintainAspectRatio: false,
                plugins: { legend: { labels: { color: '#94a3b8' } } }
            }
        });
    }
}