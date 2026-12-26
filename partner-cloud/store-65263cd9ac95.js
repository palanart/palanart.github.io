/* PALANART | partner-only workspace, based on ebbc67f */
(function() {
    const partnerCloud = window.PalanartPartnerSync;
    if (!partnerCloud?.enabled) return;
    const SESSION_KEY = "palanart_partner_cloud_view_v1";
    const roleStorage = () => window.sessionStorage;
    const CATEGORY_OPTIONS = [ {
        id: "host",
        label: "Ведущие",
        group: "Сцена и шоу"
    }, {
        id: "dj",
        label: "DJ",
        group: "Сцена и шоу"
    }, {
        id: "musician",
        label: "Музыканты",
        group: "Сцена и шоу"
    }, {
        id: "singer",
        label: "Певцы",
        group: "Сцена и шоу"
    }, {
        id: "band",
        label: "Группы",
        group: "Сцена и шоу"
    }, {
        id: "dance",
        label: "Танцевальные коллективы",
        group: "Сцена и шоу"
    }, {
        id: "performer",
        label: "Артисты",
        group: "Сцена и шоу"
    }, {
        id: "animator",
        label: "Аниматоры",
        group: "Детские и family"
    }, {
        id: "photographer",
        label: "Фотографы",
        group: "Продакшн"
    }, {
        id: "videographer",
        label: "Видеографы",
        group: "Продакшн"
    }, {
        id: "decorator",
        label: "Декораторы",
        group: "Декор и продюсирование"
    }, {
        id: "planner",
        label: "Организаторы мероприятий",
        group: "Декор и продюсирование"
    }, {
        id: "catering",
        label: "Кейтеринг",
        group: "Сервис"
    }, {
        id: "other",
        label: "Другие специалисты праздничной индустрии",
        group: "Сервис"
    } ];
    const CITY_OPTIONS = [ "Чебоксары", "Новочебоксарск", "Йошкар-Ола", "Саранск", "Казань", "Нижний Новгород", "Ульяновск", "Киров", "Ижевск", "Набережные Челны", "Уфа", "Самара", "Тольятти", "Пенза", "Саратов", "Волгоград", "Пермь", "Екатеринбург", "Оренбург", "Москва", "Санкт-Петербург", "Ярославль", "Владимир", "Рязань", "Тула", "Воронеж", "Ростов-на-Дону", "Краснодар", "Сочи", "Новосибирск", "Красноярск", "Омск", "Тюмень" ];
    function mergeCityOptions(savedCities, hiddenCities) {
        const seen = {};
        const result = [];
        function add(city) {
            const value = String(city || "").trim();
            const key = value.toLowerCase();
            if (!value || seen[key]) return;
            seen[key] = true;
            result.push(value);
        }
        const hidden = {};
        (Array.isArray(hiddenCities) ? hiddenCities : []).forEach(function(city) {
            hidden[String(city || "").trim().toLowerCase()] = true;
        });
        CITY_OPTIONS.forEach(function(city) {
            if (!hidden[city.toLowerCase()]) add(city);
        });
        (Array.isArray(savedCities) ? savedCities : []).forEach(function(city) {
            if (!hidden[String(city || "").trim().toLowerCase()]) add(city);
        });
        return result;
    }
    function normalizeDictionaries(dictionaries) {
        const source = dictionaries || {};
        return Object.assign({
            categories: CATEGORY_OPTIONS,
            plans: PLAN_OPTIONS
        }, source, {
            categories: Array.isArray(source.categories) && source.categories.length ? source.categories : CATEGORY_OPTIONS,
            plans: Array.isArray(source.plans) && source.plans.length ? source.plans : PLAN_OPTIONS,
            cities: mergeCityOptions(source.cities, source.hiddenCities)
        });
    }
    const PLAN_OPTIONS = [ {
        id: "basic",
        label: "Старт",
        categoriesLimit: 2,
        featured: false,
        featuredReviews: 0
    }, {
        id: "pro",
        label: "Про",
        categoriesLimit: 6,
        featured: false,
        featuredReviews: 2
    }, {
        id: "featured",
        label: "Витрина",
        categoriesLimit: 12,
        featured: true,
        featuredReviews: 4
    } ];
    function createSeed() {
        return {
            dictionaries: normalizeDictionaries(),
            profiles: [],
            artists: [],
            partners: [],
            tickets: [],
            documents: [],
            releases: [],
            royaltyReports: [],
            payoutRequests: [],
            ledgerEntries: [],
            notifications: [],
            studioBookings: [],
            studioServices: [ {
                id: "studio-rec",
                name: "Студийная запись",
                description: "Запись вокала или инструментов"
            }, {
                id: "studio-mix",
                name: "Сведение трека",
                description: "Сведение записанных партий"
            }, {
                id: "studio-master",
                name: "Мастеринг",
                description: "Подготовка финальной версии"
            } ]
        };
    }
    function clone(value) {
        return JSON.parse(JSON.stringify(value));
    }
    function newId(prefix) {
        return prefix + "-" + Date.now() + "-" + Math.random().toString(36).slice(2, 8);
    }
    function normalizeArray(value) {
        if (Array.isArray(value)) return value.filter(Boolean);
        if (typeof value === "string") return value.split(",").map(function(item) {
            return item.trim();
        }).filter(Boolean);
        return [];
    }
    function numeric(value, fallback) {
        const parsed = Number(value);
        return Number.isFinite(parsed) ? parsed : fallback || 0;
    }
    function saveDb(data, fromCloud) {
        const source = partnerCopies.get(data);
        if (source) {
            if (source !== currentPartnerState()) throw Error("Partner session changed");
            source.db = clone(data);
            return data;
        }
        throw Error("Partner session required");
    }
    function getDb() {
        const active = currentPartnerState();
        if (active) {
            const db = clone(active.db);
            partnerCopies.set(db, active);
            return db;
        }
        return createSeed();
    }
    function getCabinetDb() {
        return getDb();
    }
    function getSession() {
        try {
            return JSON.parse(roleStorage().getItem(SESSION_KEY) || "null");
        } catch (error) {
            return null;
        }
    }
    function setSession(session) {
        if (session.type !== "partner" && partnerState) invalidatePartner();
        const next = JSON.stringify(session);
        if (roleStorage().getItem(SESSION_KEY) !== next) ;
        roleStorage().setItem(SESSION_KEY, next);
    }
    function clearSession() {
        if (partnerState) invalidatePartner();
        roleStorage().removeItem(SESSION_KEY);
    }
    function getCurrentPartner() {
        const active = currentPartnerState();
        return active ? clone(active.db.partners[0]) : null;
    }
    const PARTNER_EXIT = partnerCloud ? "palanart_partner_cloud_exit_v1" : "palanart_partner_exit_pending_v1";
    let partnerState = null, partnerExpiryTimer = 0, partnerEpoch = 0, partnerBusy = false;
    const partnerCopies = new WeakMap;
    const partnerFields = [ "companyName", "labelName", "contactName", "phone", "city", "website", "telegram" ];
    const partnerCollections = {
        releases: "partner",
        royaltyReports: "partner",
        ledgerEntries: "partner",
        payoutRequests: "partner",
        tickets: "owner",
        documents: "owner",
        notifications: "target",
        studioBookings: "customer"
    };
    const partnerError = (message, code = "unavailable") => ({
        ok: false,
        message: message,
        code: code
    });
    const partnerInvalid = () => partnerError("Неверный e-mail или пароль партнёра.", "invalid");
    const partnerUnavailable = () => partnerError("Сервис партнёров недоступен. Проверьте соединение и повторите попытку.");
    const cleanMail = value => String(value || "").trim().toLowerCase();
    function currentPartnerState() {
        const marker = getSession();
        return partnerState && marker?.type === "partner" && marker.id === partnerState.id && marker.instance === partnerState.instance && partnerState.expiresAt > Date.now() ? partnerState : null;
    }
    function invalidatePartner() {
        partnerEpoch++;
        clearTimeout(partnerPollTimer);
        if (partnerExpiryTimer) clearTimeout(partnerExpiryTimer);
        partnerExpiryTimer = 0;
        partnerState = null;
    }
    function notifyPartnerChange() {
        if (typeof window.dispatchEvent === "function") window.dispatchEvent(new Event("palanart-partner-change"));
    }
    function closePartnerView() {
        invalidatePartner();
        if (getSession()?.type === "partner") clearSession();
    }
    function partnerProfile(payload) {
        return Object.fromEntries(partnerFields.map(key => [ key, String(payload[key] || "").trim() ]));
    }
    function partnerArtist({id: id, name: name, profileId: profileId, city: city}) {
        return {
            id: id,
            name: name || "",
            profileId: profileId || null,
            city: city || ""
        };
    }
    function packPartner(db, partner) {
        const artistIds = normalizeArray(partner.artistIds);
        const workspace = {
            artistIds: artistIds,
            team: normalizeArray(partner.team),
            artists: (db.artists || []).filter(a => artistIds.includes(a.id)).map(partnerArtist)
        };
        for (const [key, kind] of Object.entries(partnerCollections)) workspace[key] = (db[key] || []).filter(r => r[kind + "Id"] === partner.id && (kind === "partner" || r[kind + "Type"] === "partner")).map(row => {
            const {ownerId: ownerId, targetId: targetId, customerId: customerId, partnerId: partnerId, ...entry} = row;
            return entry;
        });
        return workspace;
    }
    function partnerWorkspace(profile, workspace) {
        const db = createSeed();
        db.partners = [ profile ];
        const old = null;
        const artists = new Map((old?.artists || []).map(a => [ a.id, partnerArtist(a) ]));
        for (const a of workspace.artists || []) artists.set(a.id, partnerArtist(a));
        db.artists = [ ...artists.values() ];
        for (const [key, kind] of Object.entries(partnerCollections)) db[key] = (workspace[key] || []).map(entry => ({
            ...entry,
            [kind + "Id"]: profile.id,
            ...kind === "partner" ? {} : {
                [kind + "Type"]: "partner"
            }
        }));
        return db;
    }
    function installPartner(data) {
        const {partner: partner, workspace: workspace, revision: revision, expiresAt: expiresAt} = data;
        if (!partner?.id || !workspace || !Number.isSafeInteger(revision) || !(expiresAt > Date.now())) throw Error("Invalid partner session");
        const db = partnerWorkspace(partner, workspace);
        const previous = getSession();
        const instance = previous?.type === "partner" && previous.id === partner.id && previous.instance || crypto.randomUUID();
        const directory = currentPartnerState()?.id === partner.id ? partnerState.directory : null;
        invalidatePartner();
        setSession({
            type: "partner",
            id: partner.id,
            instance: instance
        });
        partnerState = {
            id: partner.id,
            instance: instance,
            db: db,
            revision: revision,
            expiresAt: expiresAt,
            directory: directory,
            confirmed: clone(db)
        };
        const installed = partnerState;
        partnerExpiryTimer = setTimeout(() => {
            if (partnerState !== installed) return;
            closePartnerView();
            notifyPartnerChange();
        }, Math.max(0, expiresAt - Date.now()));
        lastCheck = Date.now();
        failures = 0;
        schedulePartnerPoll();
        return {
            ok: true,
            partner: clone(partner)
        };
    }
    async function partnerRequest(operation, body = {}) {
        try {
            return await partnerCloud.request(operation, body);
        } catch {
            return partnerUnavailable();
        }
    }
    let partnerPollTimer = 0, lastActivity = Date.now(), lastCheck = 0, failures = 0;
    const idleLimit = 5 * 6e4, pollInterval = 9e4;
    function remainingPollDelay() {
        return lastCheck + pollInterval * 2 ** Math.min(failures, 3) - Date.now();
    }
    function schedulePartnerPoll() {
        if (!partnerCloud) return;
        clearTimeout(partnerPollTimer);
        const state = currentPartnerState();
        if (!state || state.polling || document.hidden || navigator.onLine === false || Date.now() - lastActivity >= idleLimit) return;
        const minimum = state.saving || partnerBusy ? 1e3 : 0;
        partnerPollTimer = setTimeout(pollPartner, Math.max(minimum, remainingPollDelay()));
    }
    async function pollPartner() {
        const state = currentPartnerState();
        if (!state || state.polling || !partnerCloud) return;
        if (state.saving || partnerBusy || document.hidden || navigator.onLine === false || Date.now() - lastActivity >= idleLimit) return schedulePartnerPoll();
        clearTimeout(partnerPollTimer);
        state.polling = true;
        try {
            const result = await partnerRequest("poll", {
                partnerId: state.id,
                revision: state.revision
            });
            if (state !== currentPartnerState() || state.saving || partnerBusy) return;
            if ([ "unauthorized", "forbidden" ].includes(result.code)) {
                closePartnerView();
                notifyPartnerChange();
                return;
            }
            lastCheck = Date.now();
            failures = result.ok ? 0 : failures + 1;
            if (!result.ok || result.unchanged) window.dispatchEvent(new CustomEvent("palanart-partner-sync", {
                detail: {
                    ok: result.ok
                }
            })); else if (result.partner.id === state.id && result.revision > state.revision) {
                installPartner(result);
                window.dispatchEvent(new CustomEvent("palanart-partner-sync", {
                    detail: {
                        ok: true,
                        updated: true
                    }
                }));
            }
        } finally {
            state.polling = false;
            if (state === currentPartnerState()) schedulePartnerPoll();
        }
    }
    if (partnerCloud) {
        function wakePartner(event) {
            if (event.type !== "online") lastActivity = Date.now();
            if (event.type === "online" || remainingPollDelay() <= 0) pollPartner(); else schedulePartnerPoll();
        }
        for (const type of [ "focus", "online" ]) window.addEventListener(type, wakePartner);
        window.addEventListener("offline", () => clearTimeout(partnerPollTimer));
        document.addEventListener("visibilitychange", event => {
            if (document.hidden) clearTimeout(partnerPollTimer); else wakePartner(event);
        });
        for (const type of [ "pointerdown", "keydown", "scroll" ]) document.addEventListener(type, event => {
            if (Date.now() - lastActivity >= idleLimit) wakePartner(event); else lastActivity = Date.now();
        }, {
            passive: true
        });
    }
    async function endPartnerSession() {
        roleStorage().setItem(PARTNER_EXIT, "1");
        const result = await partnerRequest("logout");
        if (result.ok || result.code === "unauthorized") {
            roleStorage().removeItem(PARTNER_EXIT);
            return {
                ok: true
            };
        }
        if (partnerCloud) {
            roleStorage().removeItem(PARTNER_EXIT);
            return partnerError("Сеанс в этой вкладке закрыт. Сервер не подтвердил выход.");
        }
        return partnerError("Кабинет закрыт на этом устройстве. Выход на сервере будет повторён при подключении.");
    }
    async function authenticatePartner(action, payload = {}, finishSetup = false) {
        if (partnerBusy) return partnerError("Дождитесь окончания входа.", "busy");
        partnerBusy = true;
        const attempt = ++partnerEpoch;
        try {
            if (roleStorage().getItem(PARTNER_EXIT)) {
                const exit = await endPartnerSession();
                if (!exit.ok) return exit;
            }
            let data;
            if (action === "session") data = await partnerRequest(action); else {
                if (action !== "login" && action !== "register") return partnerInvalid();
                const email = cleanMail(payload.email);
                const password = String(payload.password || "");
                if (!email || !password && !finishSetup) return partnerInvalid();
                data = await partnerRequest(action, {
                    ...partnerProfile(payload),
                    email: email,
                    password: password,
                    finishSetup: finishSetup
                });
            }
            if (attempt !== partnerEpoch) return partnerError("Сеанс изменился. Повторите вход.", "stale");
            if (!data.ok) {
                if (action === "session") closePartnerView();
                return data;
            }
            lastActivity = Date.now();
            const result = installPartner(data);
            if (data.warning) result.message = data.warning;
            return result;
        } catch {
            closePartnerView();
            return partnerError("Не удалось открыть кабинет. Проверьте доступ к хранилищу браузера.");
        } finally {
            partnerBusy = false;
        }
    }
    function registerPartnerAccount(payload) {
        return authenticatePartner("register", payload);
    }
    function finishPartnerSetup(payload) {
        if (!partnerCloud) return Promise.resolve(partnerInvalid());
        return authenticatePartner("register", payload, true);
    }
    function loginPartner(email, password, newPassword) {
        return authenticatePartner("login", {
            email: email,
            password: password,
            newPassword: newPassword
        });
    }
    function restorePartnerSession() {
        return authenticatePartner("session");
    }
    async function logoutPartner() {
        closePartnerView();
        return endPartnerSession();
    }
    async function savePartnerWorkspace() {
        const state = currentPartnerState();
        if (!state) return partnerError("Сначала войдите в кабинет.", "unauthorized");
        if (state.saving) return partnerError("Сохранение уже выполняется.", "busy");
        state.saving = true;
        try {
            const result = await partnerRequest("save", {
                partnerId: state.id,
                revision: state.revision,
                workspace: packPartner(state.db, state.db.partners[0]),
                ...partnerCloud ? {
                    partner: state.db.partners[0]
                } : {}
            });
            if (state !== currentPartnerState()) return partnerError("Сеанс изменился. Войдите снова.", "stale");
            if (result.ok) return installPartner(result);
            state.db = clone(state.confirmed);
            if (result.code === "conflict") {
                const fresh = await partnerRequest("session");
                if (state !== currentPartnerState()) return partnerError("Сеанс изменился.", "stale");
                if (fresh.ok && fresh.partner.id === state.id) {
                    installPartner(fresh);
                    return partnerError("Кабинет обновлён на другом устройстве. Проверьте данные и повторите действие.", "conflict");
                }
                closePartnerView();
            }
            if ([ "unauthorized", "forbidden" ].includes(result.code)) closePartnerView();
            return result;
        } catch {
            state.db = clone(state.confirmed);
            return partnerUnavailable();
        } finally {
            state.saving = false;
        }
    }
    async function searchPartnerArtists(input) {
        const state = currentPartnerState();
        if (!partnerCloud || !state) return partnerError("Войдите в облачный кабинет.", "unauthorized");
        const query = String(input || "").trim().replace(/\s+/g, " ");
        const key = query.toLowerCase();
        if (state.directory?.key === key && Date.now() < state.directory.until) return {
            ok: true,
            more: state.directory.more
        };
        const search = state.search = Symbol();
        const result = await partnerRequest("search", {
            partnerId: state.id,
            revision: state.revision,
            query: query
        });
        if (state !== currentPartnerState() || state.search !== search) return partnerError("Кабинет обновился. Повторите поиск.", "stale");
        if (!result.ok) {
            state.directory = null;
            if ([ "unauthorized", "forbidden" ].includes(result.code)) {
                closePartnerView();
                notifyPartnerChange();
            }
            return result;
        }
        state.directory = {
            key: key,
            artists: result.artists,
            more: result.more,
            until: Date.now() + 3e5
        };
        return {
            ok: true,
            more: result.more
        };
    }
    function partnerSearchResults() {
        const state = currentPartnerState();
        if (!state?.directory || !partnerCloud) return [];
        const linked = state.db.artists;
        return state.directory.artists.filter(row => !linked.some(a => a.id === row.id || a.profileId && row.profileId === a.profileId)).map(partnerArtist);
    }
    function getArtistsForPartner(partnerId) {
        if (!partnerId || currentPartnerState()?.id !== partnerId) return [];
        const db = getDb();
        const partner = db.partners.find(function(item) {
            return item.id === partnerId;
        });
        if (!partner) return [];
        partner.artistIds = normalizeArray(partner.artistIds);
        return partner.artistIds.map(function(artistId) {
            return db.artists.find(function(artist) {
                return artist.id === artistId;
            }) || null;
        }).filter(Boolean).map(({scheduleBlocks: scheduleBlocks, ...artist}) => artist);
    }
    function linkArtistToPartner(partnerId, artistId) {
        if (!partnerId || currentPartnerState()?.id !== partnerId) return {
            ok: false,
            message: "Сначала войдите в кабинет партнёра."
        };
        const db = getDb();
        const partner = db.partners.find(function(item) {
            return item.id === partnerId;
        });
        const artist = partnerCloud ? partnerSearchResults().find(row => row.id === artistId) : db.artists.find(function(item) {
            return item.id === artistId;
        });
        if (!partner) return {
            ok: false,
            message: "Партнёр не найден."
        };
        if (!artist) return {
            ok: false,
            message: "Артист не найден."
        };
        partner.artistIds = normalizeArray(partner.artistIds);
        if (partner.artistIds.indexOf(artistId) !== -1) return {
            ok: false,
            message: "Артист уже привязан к этому партнёру."
        };
        if (partnerCloud) db.artists.push(artist);
        partner.artistIds.push(artistId);
        artist.partnerId = partnerId;
        saveDb(db);
        return {
            ok: true,
            partner: partner,
            artist: artist
        };
    }
    function unlinkArtistFromPartner(partnerId, artistId) {
        if (!partnerId || currentPartnerState()?.id !== partnerId) return {
            ok: false,
            message: "Сначала войдите в кабинет партнёра."
        };
        const db = getDb();
        const partner = db.partners.find(function(item) {
            return item.id === partnerId;
        });
        const artist = db.artists.find(function(item) {
            return item.id === artistId;
        });
        if (!partner) return {
            ok: false,
            message: "Партнёр не найден."
        };
        partner.artistIds = normalizeArray(partner.artistIds).filter(function(id) {
            return id !== artistId;
        });
        if (artist && artist.partnerId === partnerId) artist.partnerId = null;
        saveDb(db);
        return {
            ok: true
        };
    }
    function getArtistProfile(artistId) {
        const db = getDb();
        const artist = db.artists.find(function(entry) {
            return entry.id === artistId;
        });
        const profiles = db.profiles.filter(function(profile) {
            return profile.artistId === artistId && (!profile.authUserId || profile.authUserId === artist?.authUserId);
        });
        return profiles.find(function(profile) {
            return !!artist?.authUserId && profile._cloudVersion?.uid === artist.authUserId;
        }) || profiles[0] || null;
    }
    function createRelease(payload) {
        const db = getDb();
        const release = {
            id: newId("release"),
            artistId: payload.artistId || null,
            partnerId: payload.partnerId || null,
            title: (payload.title || "").trim(),
            type: (payload.type || "single").trim(),
            status: payload.status || "draft",
            genre: (payload.genre || "").trim(),
            releaseDate: payload.releaseDate || "",
            coverUrl: (payload.coverUrl || "").trim(),
            description: (payload.description || "").trim(),
            trackCount: numeric(payload.trackCount, 1),
            language: (payload.language || "").trim(),
            createdAt: (new Date).toISOString(),
            updatedAt: (new Date).toISOString()
        };
        db.releases.unshift(release);
        saveDb(db);
        return {
            ok: true,
            release: release
        };
    }
    function updateReleaseStatus(releaseId, status) {
        const db = getDb();
        const release = db.releases.find(function(item) {
            return item.id === releaseId;
        });
        if (!release) return {
            ok: false,
            message: "Релиз не найден."
        };
        release.status = status;
        release.updatedAt = (new Date).toISOString();
        saveDb(db);
        return {
            ok: true,
            release: release
        };
    }
    function getReleasesForPartner(partnerId) {
        return getCabinetDb().releases.filter(function(release) {
            return release.partnerId === partnerId;
        });
    }
    function createRoyaltyReport(payload) {
        const db = getDb();
        const report = {
            id: newId("report"),
            artistId: payload.artistId || null,
            partnerId: payload.partnerId || null,
            releaseId: payload.releaseId || null,
            periodLabel: (payload.periodLabel || "").trim(),
            grossAmount: numeric(payload.grossAmount, 0),
            netAmount: numeric(payload.netAmount, 0),
            currency: (payload.currency || "RUB").trim(),
            statementUrl: (payload.statementUrl || "").trim(),
            status: payload.status || "published",
            createdAt: (new Date).toISOString()
        };
        db.royaltyReports.unshift(report);
        db.documents.unshift({
            id: newId("doc"),
            ownerType: payload.artistId ? "artist" : payload.partnerId ? "partner" : "shared",
            ownerId: payload.artistId || payload.partnerId || null,
            kind: "royalty_report",
            title: "Финансовый отчёт · " + ((payload.periodLabel || "").trim() || "Период"),
            status: report.status || "published",
            summary: "Всего " + numeric(payload.grossAmount, 0) + " / к начислению " + numeric(payload.netAmount, 0) + " " + (payload.currency || "RUB"),
            url: (payload.statementUrl || "").trim(),
            createdAt: report.createdAt
        });
        saveDb(db);
        return {
            ok: true,
            report: report
        };
    }
    function getRoyaltyReportsForPartner(partnerId) {
        return getCabinetDb().royaltyReports.filter(function(report) {
            return report.partnerId === partnerId;
        });
    }
    function createLedgerEntry(payload) {
        const db = getDb();
        const entry = {
            id: newId("ledger"),
            artistId: payload.artistId || null,
            partnerId: payload.partnerId || null,
            type: payload.type || "credit",
            amount: numeric(payload.amount, 0),
            currency: (payload.currency || "RUB").trim(),
            source: (payload.source || "").trim(),
            note: (payload.note || "").trim(),
            createdAt: (new Date).toISOString()
        };
        db.ledgerEntries.unshift(entry);
        saveDb(db);
        return {
            ok: true,
            entry: entry
        };
    }
    function getLedgerEntriesForPartner(partnerId) {
        return getCabinetDb().ledgerEntries.filter(function(entry) {
            return entry.partnerId === partnerId;
        });
    }
    function getBalanceForPartner(partnerId) {
        return getCabinetDb().ledgerEntries.filter(function(entry) {
            return entry.partnerId === partnerId;
        }).reduce(function(sum, entry) {
            return sum + (entry.type === "debit" ? -numeric(entry.amount, 0) : numeric(entry.amount, 0));
        }, 0);
    }
    function createPayoutRequest(payload) {
        const db = getDb();
        const request = {
            id: newId("payout"),
            artistId: payload.artistId || null,
            partnerId: payload.partnerId || null,
            amount: numeric(payload.amount, 0),
            currency: (payload.currency || "RUB").trim(),
            status: payload.status || "pending",
            note: (payload.note || "").trim(),
            createdAt: (new Date).toISOString()
        };
        db.payoutRequests.unshift(request);
        db.documents.unshift({
            id: newId("doc"),
            ownerType: payload.artistId ? "artist" : payload.partnerId ? "partner" : "shared",
            ownerId: payload.artistId || payload.partnerId || null,
            kind: "payout_request",
            title: "Заявка на вывод · " + numeric(payload.amount, 0) + " " + (payload.currency || "RUB").trim(),
            status: request.status,
            summary: (payload.note || "").trim() || "Заявка на выплату создана в финансовом разделе.",
            url: "",
            createdAt: request.createdAt
        });
        saveDb(db);
        return {
            ok: true,
            request: request
        };
    }
    function createTicket(payload) {
        const db = getDb();
        const ticket = {
            id: newId("ticket"),
            ownerType: payload.ownerType || "artist",
            ownerId: payload.ownerId || null,
            subject: (payload.subject || "").trim(),
            category: (payload.category || "support").trim(),
            priority: (payload.priority || "normal").trim(),
            status: payload.status || "open",
            message: (payload.message || "").trim(),
            createdAt: (new Date).toISOString(),
            updatedAt: (new Date).toISOString()
        };
        db.tickets.unshift(ticket);
        saveDb(db);
        return {
            ok: true,
            ticket: ticket
        };
    }
    function getTicketsForOwner(ownerType, ownerId) {
        return (ownerType === "partner" ? getCabinetDb() : getDb()).tickets.filter(function(ticket) {
            return ticket.ownerType === ownerType && ticket.ownerId === ownerId;
        });
    }
    function getDocumentsForOwner(ownerType, ownerId) {
        return (ownerType === "partner" ? getCabinetDb() : getDb()).documents.filter(function(documentItem) {
            return documentItem.ownerType === ownerType && documentItem.ownerId === ownerId || documentItem.ownerType === "shared";
        });
    }
    function getPayoutRequestsForPartner(partnerId) {
        return getCabinetDb().payoutRequests.filter(function(request) {
            return request.partnerId === partnerId;
        });
    }
    function createStudioBooking(payload) {
        const db = getDb();
        const booking = {
            id: newId("booking"),
            serviceId: payload.serviceId || null,
            customerType: payload.customerType || "artist",
            customerId: payload.customerId || null,
            customerName: (payload.customerName || "").trim(),
            date: payload.date || "",
            time: payload.time || "",
            duration: (payload.duration || "").trim(),
            status: payload.status || "requested",
            note: (payload.note || "").trim(),
            createdAt: (new Date).toISOString()
        };
        db.studioBookings.unshift(booking);
        saveDb(db);
        return {
            ok: true,
            booking: booking
        };
    }
    function getStudioServices() {
        return getDb().studioServices || [];
    }
    function getStudioBookingsForCustomer(customerId) {
        return getDb().studioBookings.filter(function(booking) {
            return booking.customerId === customerId && (booking.customerType !== "partner" || currentPartnerState()?.id === customerId);
        });
    }
    function getDictionaries() {
        const db = getDb();
        return normalizeDictionaries(db.dictionaries);
    }
    function getCities() {
        const db = getDb();
        const seen = {};
        const result = [];
        function addCity(city) {
            const value = String(city || "").trim();
            const key = value.toLowerCase();
            if (!value || seen[key]) return;
            seen[key] = true;
            result.push(value);
        }
        const hiddenSet = {};
        (Array.isArray(db.dictionaries && db.dictionaries.hiddenCities) ? db.dictionaries.hiddenCities : []).forEach(function(city) {
            hiddenSet[String(city || "").trim().toLowerCase()] = true;
        });
        (getDictionaries().cities || CITY_OPTIONS).forEach(addCity);
        (db.profiles || []).forEach(function(profile) {
            if (!hiddenSet[String(profile.city || "").toLowerCase()]) addCity(profile.city);
        });
        (db.leads || []).forEach(function(lead) {
            if (!hiddenSet[String(lead.city || "").toLowerCase()]) addCity(lead.city);
        });
        (db.boardPosts || []).forEach(function(post) {
            if (!hiddenSet[String(post.city || "").toLowerCase()]) addCity(post.city);
        });
        return result.filter(function(city) {
            return !hiddenSet[city.toLowerCase()];
        });
    }
    new Set;
    Promise.resolve();
    window.MarketplaceStore = Object.freeze({
        getCities: getCities,
        getDictionaries: getDictionaries,
        getCurrentPartner: getCurrentPartner,
        getDb: getCabinetDb,
        getArtistsForPartner: getArtistsForPartner,
        getArtistProfile: getArtistProfile,
        partnerSearchResults: partnerSearchResults,
        getReleasesForPartner: getReleasesForPartner,
        getRoyaltyReportsForPartner: getRoyaltyReportsForPartner,
        getPayoutRequestsForPartner: getPayoutRequestsForPartner,
        getBalanceForPartner: getBalanceForPartner,
        getStudioBookingsForCustomer: getStudioBookingsForCustomer,
        getLedgerEntriesForPartner: getLedgerEntriesForPartner,
        getStudioServices: getStudioServices,
        getDocumentsForOwner: getDocumentsForOwner,
        getTicketsForOwner: getTicketsForOwner,
        finishPartnerSetup: finishPartnerSetup,
        registerPartnerAccount: registerPartnerAccount,
        loginPartner: loginPartner,
        logoutPartner: logoutPartner,
        savePartnerWorkspace: savePartnerWorkspace,
        unlinkArtistFromPartner: unlinkArtistFromPartner,
        updateReleaseStatus: updateReleaseStatus,
        createStudioBooking: createStudioBooking,
        searchPartnerArtists: searchPartnerArtists,
        linkArtistToPartner: linkArtistToPartner,
        createRelease: createRelease,
        createRoyaltyReport: createRoyaltyReport,
        createLedgerEntry: createLedgerEntry,
        createPayoutRequest: createPayoutRequest,
        createTicket: createTicket,
        restorePartnerSession: restorePartnerSession
    });
})();
