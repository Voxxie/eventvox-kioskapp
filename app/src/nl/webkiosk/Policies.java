package nl.webkiosk;

/**
 * Regels van de app zonder Android, zodat tests/PoliciesTest.java ze buiten een toestel kan controleren: wanneer een
 * automatische update mag installeren, hoe een crash van de app in het logboek komt, en of de WebView nieuw genoeg is.
 */
public final class Policies {
    private Policies() {}

    static final long IDLE_BEFORE_INSTALL_MS = 120000;
    static final long NO_SCAN_BEFORE_INSTALL_MS = 60 * 60000L;
    static final long UPDATE_WAIT_MAX_MS = 24 * 3600000L;

    /**
     * Waarom een klaarstaande update nog niet automatisch installeert; null: hij mag nu. Niet midden in een evenement:
     * 2 minuten niet aangeraakt, een uur geen scan of tag, en aan de lader of 's nachts (00-06). Wacht hij al 24 uur,
     * dan zonder lader of nacht (een toestel dat nooit aan de lader gaat, krijgt hem ook).
     * @param idleMs sinds de laatste aanraking, -1 als er nog geen was
     * @param sinceScanMs sinds de laatste scan of tag, -1 als er nog geen was
     * @param pendingMs hoe lang deze update al klaarstaat
     * @param hour het uur van de dag (0-23)
     */
    public static String installWaitReason(long idleMs, long sinceScanMs, long pendingMs, boolean charging, int hour) {
        return installWaitReason(false, idleMs, sinceScanMs, pendingMs, charging, hour);
    }

    /** Wat installWaitReason() geeft als er geen wifi of netwerkkabel is */
    public static final String WAIT_FOR_WIFI = "alleen via wifi of de netwerkkabel (nu mobiel internet)";

    /**
     * Zoals installWaitReason() hierboven, en via mobiel internet nooit automatisch (de bundel is duur of beperkt),
     * ook niet na 24 uur wachten: alleen met update_mobile. Nu bijwerken (beheerscherm, EventVOX) kan wel.
     * @param mobileOnly het toestel heeft nu alleen mobiel internet en update_mobile staat uit
     */
    public static String installWaitReason(boolean mobileOnly, long idleMs, long sinceScanMs, long pendingMs, boolean charging, int hour) {
        if (mobileOnly) return WAIT_FOR_WIFI;
        if (idleMs >= 0 && idleMs < IDLE_BEFORE_INSTALL_MS) return "het toestel wordt gebruikt";
        if (sinceScanMs >= 0 && sinceScanMs < NO_SCAN_BEFORE_INSTALL_MS) return "minder dan een uur na de laatste scan";
        if (pendingMs >= UPDATE_WAIT_MAX_MS) return null;
        if (!charging && hour >= 6) return "niet aan de lader (of 's nachts)";
        return null;
    }

    /** Tijden (ms, met komma's, eindigend op een komma) van de vorige crashes binnen een minuut voor now */
    public static String recentTimes(String list, long now) {
        StringBuilder sb = new StringBuilder();
        for (String x : list.split(",")) {
            try { long at = Long.parseLong(x.trim()); if (now - at < 60000) sb.append(at).append(','); } catch (NumberFormatException ignored) {}
        }
        return sb.toString();
    }

    /** Soort fout en de eerste plek in de app ("NullPointerException in MainActivity.typeText:1712"), zonder de fouttekst */
    public static String crashText(Throwable e) {
        Throwable root = e;
        while (root.getCause() != null && root.getCause() != root) root = root.getCause();
        String where = "";
        for (Throwable x : new Throwable[]{root, e}) {
            for (StackTraceElement f : x.getStackTrace()) {
                if (f.getClassName().startsWith("nl.webkiosk")) {
                    String c = f.getClassName();
                    where = " in " + c.substring(c.lastIndexOf('.') + 1) + "." + f.getMethodName() + ":" + f.getLineNumber();
                    break;
                }
            }
            if (!where.isEmpty()) break;
        }
        return root.getClass().getSimpleName() + where;
    }

    /** De oudste Chrome (WebView) waarop de scanterminal draait: zijn JavaScript gebruikt ?. en ?? (Chrome 80) */
    public static final int WEBVIEW_MIN = 80;

    /**
     * Het versienummer uit wat webViewVersion() geeft ("com.google.android.webview 138.0.7204.179" of
     * "Chrome 61.0.3163.98"): "138.0.7204.179"; "" als er geen in staat
     */
    public static String webViewNumber(String v) {
        java.util.regex.Matcher m = java.util.regex.Pattern.compile("(\\d{1,4}(\\.\\d{1,6}){1,3})").matcher(v == null ? "" : v);
        return m.find() ? m.group(1) : "";
    }

    /** Is deze WebView te oud voor de scanterminal (onder WEBVIEW_MIN)? Onbekend: nee (geen melding op een gok) */
    public static boolean webViewTooOld(String v) {
        String n = webViewNumber(v);
        if (n.isEmpty()) return false;
        try {
            return Integer.parseInt(n.substring(0, n.indexOf('.'))) < WEBVIEW_MIN;
        } catch (NumberFormatException e) {
            return false;
        }
    }

    /** Een scanner uit DataWedge (ENUMERATE_SCANNERS) die eigenlijk de camera is: INTERNAL_CAMERA, "Camera Scanner" */
    public static boolean scannerIsCamera(String id, String name) {
        String s = ((id == null ? "" : id) + " " + (name == null ? "" : name)).toUpperCase(java.util.Locale.ROOT);
        return s.contains("CAMERA");
    }

    /**
     * Mag deze pagina de camera (getUserMedia)? Alleen de website uit de instellingen: dezelfde host als url (met
     * {serial} e.d. erin) en via https; nooit een andere site die in de WebView terechtkomt
     */
    public static boolean cameraAllowed(String homeUrl, String originScheme, String originHost) {
        if (homeUrl == null || originHost == null || originHost.isEmpty()) return false;
        java.util.regex.Matcher m = java.util.regex.Pattern.compile("^[a-zA-Z][a-zA-Z0-9+.-]*://(?:[^/?#@]*@)?([^/?#:]+)").matcher(homeUrl.trim());
        if (!m.find()) return false;
        return m.group(1).equalsIgnoreCase(originHost) && "https".equalsIgnoreCase(originScheme);
    }
}
