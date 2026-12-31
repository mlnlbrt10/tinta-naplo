package hu.mlnlbrt.tintanaplo

import android.content.Context
import androidx.work.Worker
import androidx.work.WorkerParameters
import hu.mlnlbrt.tintanaplo.shared.KretaSharedConfig
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.net.HttpURLConnection
import java.net.URL
import java.net.URLEncoder
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale
import java.util.TimeZone

class KretaSyncWorker(
    appContext: Context,
    params: WorkerParameters,
) : Worker(appContext, params) {

    companion object {
        private const val FLUTTER_PREFS_NAME = "FlutterSharedPreferences"
        private const val KEY_NOTIFICATION_CONFIG = "flutter.kreta_notification_config_v1"
        private const val KEY_NOTIFICATION_SNAPSHOT = "flutter.kreta_notification_snapshot_v1"
        private const val KEY_SESSION_BACKUP = "flutter.kreta_session_backup_v2"
        private const val KEY_PROFILE_PREFS = "flutter.tinta_profile_prefs_v1"
    }

    private data class SessionData(
        val accessToken: String,
        val refreshToken: String,
        val idToken: String,
        val instituteCode: String,
        val userName: String,
        val expiresAtMs: Long,
    )

    override fun doWork(): Result {
        val prefs = applicationContext.getSharedPreferences(FLUTTER_PREFS_NAME, Context.MODE_PRIVATE)
        val configRaw = prefs.getString(KEY_NOTIFICATION_CONFIG, null)
        val configJson = configRaw?.let { runCatching { JSONObject(it) }.getOrNull() } ?: JSONObject()

        val masterEnabled = configJson.optBoolean("masterEnabled", true)
        if (!masterEnabled) return Result.success()

        val catsJson = configJson.optJSONObject("categories") ?: JSONObject()
        fun isCatEnabled(key: String, defaultEnabled: Boolean = true): Boolean =
            catsJson.optJSONObject(key)?.optBoolean("enabled", defaultEnabled) ?: defaultEnabled

        val gradeEnabled = isCatEnabled("newGrade")
        val examEnabled = isCatEnabled("newExam")
        val homeworkEnabled = isCatEnabled("newHomework", defaultEnabled = false)
        val cancelEnabled = isCatEnabled("cancelledLesson")
        val subEnabled = isCatEnabled("substitution")
        val lateEnabled = isCatEnabled("lateArrival")
        val absenceEnabled = isCatEnabled("absence")
        val msgEnabled = isCatEnabled("newMessage")
        if (!gradeEnabled &&
            !examEnabled &&
            !homeworkEnabled &&
            !cancelEnabled &&
            !subEnabled &&
            !lateEnabled &&
            !absenceEnabled &&
            !msgEnabled
        ) {
            return Result.success()
        }

        // Skip background sync while showcase demo mode is active.
        val profilePrefsRaw = prefs.getString(KEY_PROFILE_PREFS, null)
        var mommyModeOn = false
        var mommyExplicitOn = false
        if (!profilePrefsRaw.isNullOrBlank()) {
            val profileJson = runCatching { JSONObject(profilePrefsRaw) }.getOrNull()
            val extras = profileJson?.optJSONObject("extras")
            if (extras?.optBoolean("demoModeEnabled", false) == true) return Result.success()
            val uwuOn = profileJson?.optBoolean("uwuModeEnabled", false) == true
            val mommyUnlocked =
                prefs.getBoolean("flutter.mommy_mode_unlocked", false) &&
                    extras?.optBoolean("mommy_mode_unlocked", false) == true
            mommyModeOn = mommyUnlocked && !uwuOn && extras?.optBoolean("devMommyModeEnabled", false) == true
            mommyExplicitOn = mommyModeOn && extras?.optString("devMommyModeTier", "basic") == "explicit"
        }

        var session = loadSession(prefs) ?: return Result.success()
        if (session.instituteCode.isBlank() || session.refreshToken.isBlank()) {
            return Result.success()
        }

        if (session.accessToken.isBlank() || System.currentTimeMillis() + 60_000L >= session.expiresAtMs) {
            val refreshed = refreshSession(prefs, session)
            if (refreshed != null) {
                session = refreshed
            } else if (System.currentTimeMillis() >= session.expiresAtMs) {
                return Result.retry()
            }
        }

        val acctKey = "${session.instituteCode.trim()}|${session.userName.trim().ifEmpty { "default" }}"
        val snapshotsRoot = prefs.getString(KEY_NOTIFICATION_SNAPSHOT, null)
            ?.let { runCatching { JSONObject(it) }.getOrNull() }
            ?: JSONObject()
        val prevSnapshot = snapshotsRoot.optJSONObject(acctKey) ?: JSONObject()
        val initialized = prevSnapshot.optBoolean("initialized", false)
        val omissionsInitialized =
            prevSnapshot.optBoolean("omissionsInitialized", false) || prevSnapshot.has("lateArrivalIds")
        val messagesInitialized =
            prevSnapshot.optBoolean("messagesInitialized", false) || prevSnapshot.has("messageIds")
        val homeworksInitialized =
            prevSnapshot.optBoolean("homeworksInitialized", false) || prevSnapshot.has("homeworkIds")

        val prevGrades = jsonArrayToSet(prevSnapshot.optJSONArray("gradeIds"))
        val prevTests = jsonArrayToSet(prevSnapshot.optJSONArray("testIds"))
        val prevHomeworks = jsonArrayToSet(prevSnapshot.optJSONArray("homeworkIds"))
        val prevCancelled = jsonArrayToSet(prevSnapshot.optJSONArray("cancelledLessonIds"))
        val prevSubstituted = jsonArrayToSet(prevSnapshot.optJSONArray("substitutedLessonIds"))
        val prevLate = jsonArrayToSet(prevSnapshot.optJSONArray("lateArrivalIds"))
        val prevAbsence = jsonArrayToSet(prevSnapshot.optJSONArray("absenceIds"))
        val prevMessages = jsonArrayToSet(prevSnapshot.optJSONArray("messageIds"))

        val baseApi = "https://${session.instituteCode}.${KretaSharedConfig.KRETA_BASE_DOMAIN}"
        val gradesArr = fetchJsonArray("$baseApi${KretaSharedConfig.ENDPOINT_GRADES}", session.accessToken)
        val testsArr = fetchJsonArray("$baseApi${KretaSharedConfig.ENDPOINT_TESTS}", session.accessToken)

        val dateQueryFmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)
        val cal = Calendar.getInstance()
        val fromStr = dateQueryFmt.format(cal.time)
        cal.add(Calendar.DAY_OF_YEAR, 7)
        val toStr = dateQueryFmt.format(cal.time)
        val lessonsArr = fetchJsonArray(
            "$baseApi${KretaSharedConfig.ENDPOINT_TIMETABLE}?datumTol=$fromStr&datumIg=$toStr",
            session.accessToken,
        )
        val hwCal = Calendar.getInstance().apply { add(Calendar.DAY_OF_YEAR, -30) }
        val hwFromStr = dateQueryFmt.format(hwCal.time)
        val homeworksArr = if (homeworkEnabled || !homeworksInitialized) {
            fetchJsonArray(
                "$baseApi${KretaSharedConfig.ENDPOINT_HOMEWORKS}?datumTol=$hwFromStr",
                session.accessToken,
            )
        } else {
            null
        }
        val omissionsArr = fetchJsonArray(
            "$baseApi/ellenorzo/v3/sajat/Mulasztasok",
            session.accessToken,
        )
        val messagesArr = fetchEugyintezesJsonArray(
            "https://eugyintezes.e-kreta.hu/integration-kretamobile-api/v1/kommunikacio/postaladaelemek/sajat",
            session.accessToken,
        ) ?: fetchEugyintezesJsonArray(
            "https://eugyintezes.e-kreta.hu/api/v1/kommunikacio/postaladaelemek/beerkezett",
            session.accessToken,
        )

        if (gradesArr == null && testsArr == null && lessonsArr == null && omissionsArr == null && messagesArr == null && homeworksArr == null) {
            return Result.retry()
        }

        val currentGrades = mutableSetOf<String>()
        val currentTests = mutableSetOf<String>()
        val currentHomeworks = mutableSetOf<String>()
        val currentCancelled = mutableSetOf<String>()
        val currentSubstituted = mutableSetOf<String>()
        val currentLate = mutableSetOf<String>()
        val currentAbsence = mutableSetOf<String>()
        val currentMessages = mutableSetOf<String>()

        val shortDateFmt = SimpleDateFormat("MM. dd.", Locale.getDefault())

        // 1. Diff grades
        if (gradesArr != null) {
            val gradeCatObj = catsJson.optJSONObject("newGrade")
            val defaultGradeTitleTpl = gradeCatObj?.optString("titleTemplate")
                ?.takeIf { it.isNotBlank() } ?: "Új jegy: {grade} ({subject})"
            val defaultGradeBodyTpl = gradeCatObj?.optString("bodyTemplate")
                ?.takeIf { it.isNotBlank() } ?: "{topic} • Súly: {weight} • {teacher}"
            val gradeOverrides = gradeCatObj?.optJSONObject("gradeTemplates")

            for (i in 0 until gradesArr.length()) {
                val g = gradesArr.optJSONObject(i) ?: continue
                val subjObj = g.optJSONObject("Tantargy")
                val subjectName = subjObj?.optCleanString("Nev").orEmpty().ifEmpty { "Tantárgy" }
                val recordedRaw = g.optCleanString("KeszitesDatuma").ifBlank { g.optCleanString("RogzitesDatuma") }
                val numericNum = if (!g.isNull("SzamErtek")) g.optInt("SzamErtek", 0) else 0
                val numericVal = if (!g.isNull("SzamErtek")) g.optInt("SzamErtek").toString() else ""
                val shortStr = g.optCleanString("SzovegesErtekelesRovidNev")
                val strVal = g.optCleanString("SzovegesErtek")
                val gradeText = numericVal.ifEmpty { shortStr.ifEmpty { strVal } }

                val uid = g.optCleanString("Uid").ifEmpty {
                    "${subjectName}_${recordedRaw}_$gradeText"
                }
                currentGrades.add(uid)

                if (initialized && gradeEnabled &&
                    !prevGrades.contains(uid) &&
                    !KretaNotificationDispatcher.isAlreadyNotified(prefs, acctKey, "grade", uid)
                ) {
                    val weight = g.optInt("SulySzazalekErteke", 100).let { if (it > 0) "$it%" else "100%" }
                    val teacher = g.optCleanString("ErtekeloTanarNeve")
                    val topic = g.optCleanString("Tema").ifEmpty {
                        g.optJSONObject("Mod")?.optCleanString("Leiras").orEmpty()
                            .ifEmpty { g.optJSONObject("Tipus")?.optCleanString("Leiras").orEmpty() }
                    }
                    val dateLabel = parseAndFormatDate(recordedRaw, shortDateFmt)
                    val values = mapOf(
                        "{subject}" to subjectName,
                        "{grade}" to gradeText,
                        "{weight}" to weight,
                        "{teacher}" to teacher,
                        "{room}" to "",
                        "{date}" to dateLabel,
                        "{topic}" to topic,
                        "{substitute_teacher}" to "",
                        "{lesson_number}" to "",
                    )
                    val overrideObj = if (numericNum in 1..5) gradeOverrides?.optJSONObject(numericNum.toString()) else null
                    val titleTpl = overrideObj?.optString("titleTemplate")?.takeIf { it.isNotBlank() }
                        ?: defaultGradeTitleTpl
                    val bodyTpl = overrideObj?.optString("bodyTemplate")?.takeIf { it.isNotBlank() }
                        ?: defaultGradeBodyTpl
                    val surpriseGradesOn =
                        KretaNotificationDispatcher.isSurpriseGradesEnabled(applicationContext)
                    var title: String
                    var body: String
                    if (surpriseGradesOn) {
                        title = "Új jegy érkezett! 🎁"
                        body = if (subjectName.isNotBlank()) {
                            "$subjectName • Koppints a meglepetés felfedéséhez!"
                        } else {
                            "Koppints a meglepetés jegy felfedéséhez!"
                        }
                    } else {
                        title = KretaNotificationDispatcher.renderTemplate(titleTpl, values)
                            .ifEmpty { "Új jegy: $subjectName" }
                        body = KretaNotificationDispatcher.buildGradeNotificationBody(
                            bodyTpl,
                            subjectName,
                            if (numericNum in 1..5) numericNum else null,
                            values,
                        )
                        if (mommyModeOn) {
                            val transformed = KretaNotificationDispatcher.applyMommyNotificationCopy(
                                category = "newGrade",
                                title = title,
                                body = body,
                                gradeValue = if (numericNum in 1..5) numericNum else null,
                                subject = subjectName,
                                isExplicit = mommyExplicitOn,
                            )
                            title = transformed.first
                            body = transformed.second
                        }
                    }
                    KretaNotificationDispatcher.markNotified(prefs, acctKey, "grade", uid)
                    val subjectUid = subjObj?.optCleanString("Uid").orEmpty()
                    val weightNum = g.optInt("SulySzazalekErteke", 100).let { if (it > 0) it else 100 }
                    val payload = KretaNotificationDispatcher.buildDeepLinkPayloadJson(
                        type = "grade",
                        id = uid,
                        date = recordedRaw.take(10),
                        extra = mapOf(
                            "subject" to subjectName,
                            "subjectUid" to subjectUid,
                            "numericValue" to (if (numericNum in 1..5) numericNum else null),
                            "strValue" to strVal.ifEmpty { gradeText },
                            "topic" to topic,
                            "weight" to weightNum,
                            "teacher" to teacher,
                            "recordedAt" to recordedRaw,
                        ),
                    )
                    KretaNotificationDispatcher.showNotification(
                        applicationContext,
                        KretaNotificationDispatcher.stableNotificationId("grade", uid),
                        "newGrade",
                        title,
                        body,
                        payloadJson = payload,
                    )
                }
            }
        } else {
            currentGrades.addAll(prevGrades)
        }

        // 2. Diff announced tests/exams
        if (testsArr != null) {
            val titleTpl = catsJson.optJSONObject("newExam")?.optString("titleTemplate")
                ?.takeIf { it.isNotBlank() } ?: "Új számonkérés: {subject}"
            val bodyTpl = catsJson.optJSONObject("newExam")?.optString("bodyTemplate")
                ?.takeIf { it.isNotBlank() } ?: "{topic} • {date} ({lesson_number}. óra) • {teacher}"

            for (i in 0 until testsArr.length()) {
                val t = testsArr.optJSONObject(i) ?: continue
                val subjObj = t.optJSONObject("Tantargy")
                val subjectName = t.optCleanString("TantargyNeve")
                    .ifEmpty { subjObj?.optCleanString("Nev").orEmpty() }
                    .ifEmpty { "Tantárgy" }
                val dateRaw = t.optCleanString("Datum").ifBlank { t.optCleanString("BejelentesDatuma") }
                val lessonNum = if (!t.isNull("OrarendiOraOraszama")) t.optInt("OrarendiOraOraszama", 0) else 0
                val uid = t.optCleanString("Uid").ifEmpty {
                    "${subjectName}_${dateRaw}_$lessonNum"
                }
                currentTests.add(uid)

                if (initialized && examEnabled &&
                    !prevTests.contains(uid) &&
                    !KretaNotificationDispatcher.isAlreadyNotified(prefs, acctKey, "exam", uid)
                ) {
                    val teacher = t.optCleanString("RogzitoTanarNeve")
                    val topic = t.optCleanString("Temaja")
                        .ifEmpty { t.optJSONObject("Modja")?.optCleanString("Leiras").orEmpty() }
                    val dateLabel = parseAndFormatDate(dateRaw, shortDateFmt)
                    val values = mapOf(
                        "{subject}" to subjectName,
                        "{grade}" to "",
                        "{weight}" to "",
                        "{teacher}" to teacher,
                        "{room}" to "",
                        "{date}" to dateLabel,
                        "{topic}" to topic,
                        "{substitute_teacher}" to "",
                        "{lesson_number}" to if (lessonNum > 0) lessonNum.toString() else "",
                    )
                    var title = KretaNotificationDispatcher.renderTemplate(titleTpl, values)
                        .ifEmpty { "Új számonkérés: $subjectName" }
                    var body = KretaNotificationDispatcher.renderTemplate(bodyTpl, values)
                    if (mommyModeOn) {
                        val transformed = KretaNotificationDispatcher.applyMommyNotificationCopy(
                            category = "newExam",
                            title = title,
                            body = body,
                            isExplicit = mommyExplicitOn,
                        )
                        title = transformed.first
                        body = transformed.second
                    }
                    KretaNotificationDispatcher.markNotified(prefs, acctKey, "exam", uid)
                    val payload = KretaNotificationDispatcher.buildDeepLinkPayloadJson(
                        type = "exam",
                        id = uid,
                        date = dateRaw.take(10),
                    )
                    KretaNotificationDispatcher.showNotification(
                        applicationContext,
                        KretaNotificationDispatcher.stableNotificationId("exam", uid),
                        "newExam",
                        title,
                        body,
                        payloadJson = payload,
                    )
                }
            }
        } else {
            currentTests.addAll(prevTests)
        }

        // 3. Diff cancelled & substituted upcoming lessons (today + next 7 days).
        // Never fire substitution or cancellation alerts for lessons that already ended.
        if (lessonsArr != null) {
            val nowMs = System.currentTimeMillis()
            val cancelTitleTpl = catsJson.optJSONObject("cancelledLesson")?.optCleanString("titleTemplate")
                ?.takeIf { it.isNotBlank() } ?: "Elmaradt óra: {subject}"
            val cancelBodyTpl = catsJson.optJSONObject("cancelledLesson")?.optCleanString("bodyTemplate")
                ?.takeIf { it.isNotBlank() } ?: "{date} • {lesson_number}. óra • Terem: {room}"
            val subTitleTpl = catsJson.optJSONObject("substitution")?.optCleanString("titleTemplate")
                ?.takeIf { it.isNotBlank() } ?: "Helyettesítés: {subject}"
            val subBodyTpl = catsJson.optJSONObject("substitution")?.optCleanString("bodyTemplate")
                ?.takeIf { it.isNotBlank() } ?: "{lesson_number}. óra • Helyettesítő: {substitute_teacher} • Terem: {room}"

            val localYmdFmt = SimpleDateFormat("yyyy-MM-dd", Locale.US)

            for (i in 0 until lessonsArr.length()) {
                val l = lessonsArr.optJSONObject(i) ?: continue
                val rawUid = l.optCleanString("Uid")
                if (rawUid.startsWith("inactive_period_")) continue

                val subjObj = l.optJSONObject("Tantargy")
                val subjectName = subjObj?.optCleanString("Nev").orEmpty()
                    .ifEmpty { l.optCleanString("Nev") }
                    .ifEmpty { "Tanóra" }
                val startRaw = l.optCleanString("KezdetIdopont")
                val endRaw = l.optCleanString("VegIdopont")
                val parsedStartMs = parseIsoDate(startRaw)
                val endMs = parseIsoDate(endRaw) ?: parsedStartMs?.let { it + 45L * 60_000L }
                val isLessonEnded = endMs != null && endMs <= nowMs
                val lessonNum = if (!l.isNull("Oraszam")) l.optInt("Oraszam", 0) else 0
                val startMs = parseIsoDate(startRaw)
                val dateYmd = if (startMs != null) {
                    localYmdFmt.format(Date(startMs))
                } else {
                    startRaw.take(10)
                }
                val identityBase = if (rawUid.isNotEmpty()) {
                    "$rawUid::$dateYmd::p$lessonNum"
                } else {
                    "${dateYmd}_p${lessonNum}_${subjectName.lowercase(Locale.ROOT)}"
                }
                val legacyBase = rawUid.ifEmpty {
                    "${startRaw}_${if (lessonNum > 0) lessonNum else ""}_$subjectName"
                }

                val stateObj = l.optJSONObject("Allapot")
                val stateName = stateObj?.optCleanString("Nev")?.lowercase(Locale.ROOT).orEmpty()
                val stateDesc = stateObj?.optCleanString("Leiras")?.lowercase(Locale.ROOT).orEmpty()
                val isCancelled = stateName == "elmaradt" ||
                    stateName.contains("elmarad") ||
                    stateDesc.contains("elmarad")

                val rawSubTeacher = l.optCleanString("HelyettesTanarNeve")
                val room = l.optCleanString("TeremNeve")
                val teacher = l.optCleanString("TanarNeve")
                val topic = l.optCleanString("Tema")
                val validSubTeacher = if (isValidSubstituteTeacher(rawSubTeacher, teacher)) {
                    rawSubTeacher
                } else {
                    ""
                }
                val hasExplicitSubFlag = stateName.contains("helyettes") ||
                    stateDesc.contains("helyettes")
                val isSubstituted = !isCancelled && (
                    validSubTeacher.isNotEmpty() ||
                        (hasExplicitSubFlag && (room.isNotEmpty() || topic.isNotEmpty()))
                    )
                val dateLabel = parseAndFormatDate(startRaw, shortDateFmt)
                val lessonNumStr = if (lessonNum > 0) lessonNum.toString() else ""

                if (isCancelled) {
                    val cancelKey = "cancel::$identityBase"
                    currentCancelled.add(cancelKey)
                    val alreadySeen = prevCancelled.contains(cancelKey) ||
                        prevCancelled.contains(legacyBase)
                    if (!isLessonEnded && initialized && cancelEnabled && !alreadySeen &&
                        !KretaNotificationDispatcher.isAlreadyNotified(prefs, acctKey, "cancelledLesson", cancelKey)
                    ) {
                        val values = mapOf(
                            "{subject}" to subjectName,
                            "{grade}" to "",
                            "{weight}" to "",
                            "{teacher}" to teacher,
                            "{room}" to room,
                            "{date}" to dateLabel,
                            "{topic}" to topic,
                            "{substitute_teacher}" to "",
                            "{lesson_number}" to lessonNumStr,
                        )
                        val title = KretaNotificationDispatcher.renderTemplate(cancelTitleTpl, values)
                            .ifEmpty { "Elmaradt óra: $subjectName" }
                        val body = KretaNotificationDispatcher.renderTemplate(cancelBodyTpl, values)
                            .ifEmpty { "Elmaradt óra" }
                        KretaNotificationDispatcher.markNotified(prefs, acctKey, "cancelledLesson", cancelKey)
                        val payload = KretaNotificationDispatcher.buildDeepLinkPayloadJson(
                            type = "timetable",
                            id = rawUid.ifEmpty { identityBase },
                            date = dateYmd,
                        )
                        KretaNotificationDispatcher.showNotification(
                            applicationContext,
                            KretaNotificationDispatcher.stableNotificationId("cancelledLesson", cancelKey),
                            "cancelledLesson",
                            title,
                            body,
                            payloadJson = payload,
                        )
                    }
                } else if (isSubstituted) {
                    val changeHash = fnv1a32Hex(
                        "${validSubTeacher.lowercase(Locale.ROOT)}|${room.lowercase(Locale.ROOT)}|$stateName",
                    )
                    val subKey = "sub::$identityBase::$changeHash"
                    currentSubstituted.add(subKey)
                    val legacySubKey = if (validSubTeacher.isNotEmpty()) "$legacyBase::$validSubTeacher" else ""
                    val alreadySeen = prevSubstituted.contains(subKey) ||
                        (legacySubKey.isNotEmpty() && prevSubstituted.contains(legacySubKey))
                    if (!isLessonEnded && initialized && subEnabled && !alreadySeen &&
                        !KretaNotificationDispatcher.isAlreadyNotified(prefs, acctKey, "substitution", subKey)
                    ) {
                        val values = mapOf(
                            "{subject}" to subjectName,
                            "{grade}" to "",
                            "{weight}" to "",
                            "{teacher}" to teacher,
                            "{room}" to room,
                            "{date}" to dateLabel,
                            "{topic}" to topic,
                            "{substitute_teacher}" to validSubTeacher,
                            "{lesson_number}" to lessonNumStr,
                        )
                        val title = KretaNotificationDispatcher.renderTemplate(subTitleTpl, values)
                            .ifEmpty { "Helyettesítés: $subjectName" }
                        val body = KretaNotificationDispatcher.renderTemplate(subBodyTpl, values)
                        KretaNotificationDispatcher.markNotified(prefs, acctKey, "substitution", subKey)
                        val payload = KretaNotificationDispatcher.buildDeepLinkPayloadJson(
                            type = "timetable",
                            id = rawUid.ifEmpty { identityBase },
                            date = dateYmd,
                        )
                        KretaNotificationDispatcher.showNotification(
                            applicationContext,
                            KretaNotificationDispatcher.stableNotificationId("substitution", subKey),
                            "substitution",
                            title,
                            body,
                            payloadJson = payload,
                        )
                    }
                }
            }
        } else {
            currentCancelled.addAll(prevCancelled)
            currentSubstituted.addAll(prevSubstituted)
        }

        // 4. Diff omissions (late arrivals & absences)
        if (omissionsArr != null) {
            val lateTitleTpl = catsJson.optJSONObject("lateArrival")?.optString("titleTemplate")
                ?.takeIf { it.isNotBlank() } ?: "Késés: {subject} ({minutes} perc)"
            val lateBodyTpl = catsJson.optJSONObject("lateArrival")?.optString("bodyTemplate")
                ?.takeIf { it.isNotBlank() } ?: "{date} • {lesson_number}. óra • {teacher}"
            val absTitleTpl = catsJson.optJSONObject("absence")?.optString("titleTemplate")
                ?.takeIf { it.isNotBlank() } ?: "Hiányzás: {subject}"
            val absBodyTpl = catsJson.optJSONObject("absence")?.optString("bodyTemplate")
                ?.takeIf { it.isNotBlank() } ?: "{date} • {lesson_number}. óra • {excused_status} ({type})"

            for (i in 0 until omissionsArr.length()) {
                val o = omissionsArr.optJSONObject(i) ?: continue
                val subjObj = o.optJSONObject("Tantargy")
                val subjectName = subjObj?.optCleanString("Nev").orEmpty()
                    .ifEmpty { o.optCleanString("TantargyNev") }
                    .ifEmpty { o.optCleanString("TantargyNeve") }
                    .ifEmpty { "Egyéb / Ismeretlen tantárgy" }
                val dateRaw = o.optCleanString("Datum").ifBlank { o.optCleanString("KeszitesDatuma") }
                val oraObj = o.optJSONObject("Ora")
                val lessonNum = if (oraObj != null && !oraObj.isNull("Oraszam")) {
                    oraObj.optInt("Oraszam", 0)
                } else {
                    0
                }
                val lateMin = if (!o.isNull("KesesPercben")) o.optInt("KesesPercben", 0) else 0
                val typeObj = o.optJSONObject("Tipus")
                val typeName = typeObj?.optCleanString("Nev")?.lowercase(Locale.ROOT).orEmpty()
                val typeDesc = typeObj?.optCleanString("Leiras").orEmpty()
                val isLate = lateMin > 0 ||
                    typeName.contains("keses") ||
                    typeDesc.lowercase().contains("késés")

                val uid = o.optCleanString("Uid").ifEmpty {
                    "${subjectName}_${dateRaw}_${lessonNum}_$lateMin"
                }
                val dateLabel = parseAndFormatDate(dateRaw, shortDateFmt)
                val teacher = o.optCleanString("RogzitoTanarNeve")
                val stateHu = when (o.optCleanString("IgazolasAllapota")) {
                    "Igazolt" -> "Igazolt"
                    "Igazolatlan" -> "Igazolatlan"
                    "Igazolando" -> "Igazolandó"
                    else -> "Ismeretlen"
                }
                val modeDesc = o.optJSONObject("Mod")?.optCleanString("Leiras").orEmpty()
                val resolvedType = typeDesc.ifEmpty { modeDesc }.ifEmpty {
                    if (isLate) "Késés" else "Hiányzás"
                }

                if (isLate) {
                    currentLate.add(uid)
                    if (initialized && omissionsInitialized && lateEnabled &&
                        !prevLate.contains(uid) &&
                        !KretaNotificationDispatcher.isAlreadyNotified(prefs, acctKey, "lateArrival", uid)
                    ) {
                        val values = mapOf(
                            "{subject}" to subjectName,
                            "{grade}" to "",
                            "{weight}" to "",
                            "{teacher}" to teacher,
                            "{room}" to "",
                            "{date}" to dateLabel,
                            "{topic}" to resolvedType,
                            "{substitute_teacher}" to "",
                            "{lesson_number}" to if (lessonNum > 0) lessonNum.toString() else "",
                            "{minutes}" to lateMin.toString(),
                            "{excused_status}" to stateHu,
                            "{type}" to resolvedType,
                            "{sender}" to "",
                            "{title}" to "",
                            "{preview}" to "",
                        )
                        var title = KretaNotificationDispatcher.renderTemplate(lateTitleTpl, values)
                            .ifEmpty { "Késés: $subjectName" }
                        var body = KretaNotificationDispatcher.renderTemplate(lateBodyTpl, values)
                        if (mommyModeOn) {
                            val transformed = KretaNotificationDispatcher.applyMommyNotificationCopy(
                                category = "lateArrival",
                                title = title,
                                body = body,
                                isExplicit = mommyExplicitOn,
                            )
                            title = transformed.first
                            body = transformed.second
                        }
                        KretaNotificationDispatcher.markNotified(prefs, acctKey, "lateArrival", uid)
                        val payload = KretaNotificationDispatcher.buildDeepLinkPayloadJson(
                            type = "timetable",
                            id = uid,
                            date = dateRaw.take(10),
                        )
                        KretaNotificationDispatcher.showNotification(
                            applicationContext,
                            KretaNotificationDispatcher.stableNotificationId("lateArrival", uid),
                            "lateArrival",
                            title,
                            body,
                            payloadJson = payload,
                        )
                    }
                } else {
                    currentAbsence.add(uid)
                    if (initialized && omissionsInitialized && absenceEnabled &&
                        !prevAbsence.contains(uid) &&
                        !KretaNotificationDispatcher.isAlreadyNotified(prefs, acctKey, "absence", uid)
                    ) {
                        val values = mapOf(
                            "{subject}" to subjectName,
                            "{grade}" to "",
                            "{weight}" to "",
                            "{teacher}" to teacher,
                            "{room}" to "",
                            "{date}" to dateLabel,
                            "{topic}" to resolvedType,
                            "{substitute_teacher}" to "",
                            "{lesson_number}" to if (lessonNum > 0) lessonNum.toString() else "",
                            "{minutes}" to "",
                            "{excused_status}" to stateHu,
                            "{type}" to resolvedType,
                            "{sender}" to "",
                            "{title}" to "",
                            "{preview}" to "",
                        )
                        var title = KretaNotificationDispatcher.renderTemplate(absTitleTpl, values)
                            .ifEmpty { "Hiányzás: $subjectName" }
                        var body = KretaNotificationDispatcher.renderTemplate(absBodyTpl, values)
                        if (mommyModeOn) {
                            val transformed = KretaNotificationDispatcher.applyMommyNotificationCopy(
                                category = "absence",
                                title = title,
                                body = body,
                                isExplicit = mommyExplicitOn,
                            )
                            title = transformed.first
                            body = transformed.second
                        }
                        KretaNotificationDispatcher.markNotified(prefs, acctKey, "absence", uid)
                        val payload = KretaNotificationDispatcher.buildDeepLinkPayloadJson(
                            type = "timetable",
                            id = uid,
                            date = dateRaw.take(10),
                        )
                        KretaNotificationDispatcher.showNotification(
                            applicationContext,
                            KretaNotificationDispatcher.stableNotificationId("absence", uid),
                            "absence",
                            title,
                            body,
                            payloadJson = payload,
                        )
                    }
                }
            }
        } else {
            currentLate.addAll(prevLate)
            currentAbsence.addAll(prevAbsence)
        }

        // 5. Diff unread incoming messages
        if (messagesArr != null) {
            val msgTitleTpl = catsJson.optJSONObject("newMessage")?.optString("titleTemplate")
                ?.takeIf { it.isNotBlank() } ?: "Új üzenet: {sender}"
            val msgBodyTpl = catsJson.optJSONObject("newMessage")?.optString("bodyTemplate")
                ?.takeIf { it.isNotBlank() } ?: "{title} • {preview}"

            for (i in 0 until messagesArr.length()) {
                val item = messagesArr.optJSONObject(i) ?: continue
                if (item.optBoolean("isToroltElem", false)) continue
                val tipusKod = item.optJSONObject("tipus")?.optString("kod")?.uppercase()?.trim().orEmpty()
                if (tipusKod.contains("ELKULD")) continue
                if (item.optBoolean("isElolvasva", false)) continue

                val nested = item.optJSONObject("uzenet")
                val rawUid = item.opt("azonosito")?.toString()?.trim().orEmpty()
                if (rawUid.isEmpty()) continue
                val msgKey = "msg:$rawUid"
                currentMessages.add(msgKey)

                if (initialized && messagesInitialized && msgEnabled &&
                    !prevMessages.contains(msgKey) &&
                    !KretaNotificationDispatcher.isAlreadyNotified(prefs, acctKey, "message", rawUid)
                ) {
                    val sender = (nested?.optString("feladoNev") ?: "").ifBlank {
                        item.optString("uzenetFeladoNev")
                    }.trim().ifEmpty { "KRÉTA Üzenet" }
                    val msgSubject = (nested?.optString("targy") ?: "").ifBlank {
                        item.optString("uzenetTargy")
                    }.trim()
                    val rawBody = (nested?.optString("szoveg") ?: "").ifBlank {
                        item.optString("uzenetSzoveg")
                    }
                    val cleanPreview = stripHtmlAndTruncate(rawBody)
                    val sentRaw = (nested?.optString("kuldesDatum") ?: "").ifBlank {
                        item.optString("uzenetKuldesDatum")
                    }
                    val dateLabel = parseAndFormatDate(sentRaw, shortDateFmt)
                    val values = mapOf(
                        "{subject}" to msgSubject,
                        "{grade}" to "",
                        "{weight}" to "",
                        "{teacher}" to sender,
                        "{room}" to "",
                        "{date}" to dateLabel,
                        "{topic}" to msgSubject,
                        "{substitute_teacher}" to "",
                        "{lesson_number}" to "",
                        "{minutes}" to "",
                        "{excused_status}" to "",
                        "{type}" to "Üzenet",
                        "{sender}" to sender,
                        "{title}" to msgSubject,
                        "{preview}" to cleanPreview,
                    )
                    var title = KretaNotificationDispatcher.renderTemplate(msgTitleTpl, values)
                        .ifEmpty { "Új üzenet: $sender" }
                    var body = KretaNotificationDispatcher.renderTemplate(msgBodyTpl, values)
                    if (mommyModeOn) {
                        val transformed = KretaNotificationDispatcher.applyMommyNotificationCopy(
                            category = "newMessage",
                            title = title,
                            body = body,
                            isExplicit = mommyExplicitOn,
                        )
                        title = transformed.first
                        body = transformed.second
                    }
                    KretaNotificationDispatcher.markNotified(prefs, acctKey, "message", rawUid)
                    val payload = KretaNotificationDispatcher.buildDeepLinkPayloadJson(
                        type = "message",
                        id = rawUid,
                        date = sentRaw.take(10),
                    )
                    KretaNotificationDispatcher.showNotification(
                        applicationContext,
                        KretaNotificationDispatcher.stableNotificationId("message", rawUid),
                        "newMessage",
                        title,
                        body,
                        payloadJson = payload,
                    )
                }
            }
        } else {
            currentMessages.addAll(prevMessages)
        }

        if (homeworksArr != null) {
            val hwCat = catsJson.optJSONObject("newHomework")
            val hwTitleTpl = hwCat?.optString("titleTemplate")?.takeIf { it.isNotBlank() }
                ?: "Új házi: {subject}"
            val hwBodyTpl = hwCat?.optString("bodyTemplate")?.takeIf { it.isNotBlank() }
                ?: "Határidő: {due_date} • {teacher}"

            for (i in 0 until homeworksArr.length()) {
                val item = homeworksArr.optJSONObject(i) ?: continue
                val uid = item.optString("Uid").trim()
                val subject = item.optJSONObject("Tantargy")?.optString("Nev")?.trim()
                    ?.takeIf { it.isNotBlank() }
                    ?: item.optString("TantargyNeve").trim().ifEmpty { "Tantárgy" }
                val dueRaw = item.optString("HataridoDatuma").trim()
                val startRaw = item.optString("FeladasDatuma").trim()
                val key = uid.ifEmpty { "${subject}_${dueRaw}_${startRaw}" }
                currentHomeworks.add(key)

                if (initialized && homeworksInitialized && homeworkEnabled && !prevHomeworks.contains(key)) {
                    if (KretaNotificationDispatcher.isAlreadyNotified(prefs, acctKey, "homework", key)) {
                        continue
                    }
                    val teacher = item.optString("RogzitoTanarNeve").trim()
                    val dueDateLabel = parseAndFormatDate(dueRaw, shortDateFmt)
                    val values = mapOf(
                        "{subject}" to subject,
                        "{grade}" to "",
                        "{weight}" to "",
                        "{teacher}" to teacher,
                        "{room}" to "",
                        "{date}" to dueDateLabel,
                        "{due_date}" to dueDateLabel,
                        "{topic}" to "",
                        "{substitute_teacher}" to "",
                        "{lesson_number}" to "",
                        "{minutes}" to "",
                        "{excused_status}" to "",
                        "{type}" to "Házi feladat",
                        "{sender}" to "",
                        "{title}" to "",
                        "{preview}" to "",
                    )
                    var title = KretaNotificationDispatcher.renderTemplate(hwTitleTpl, values)
                        .ifEmpty { "Új házi: $subject" }
                    var body = KretaNotificationDispatcher.renderTemplate(hwBodyTpl, values)
                    if (mommyModeOn) {
                        val transformed = KretaNotificationDispatcher.applyMommyNotificationCopy(
                            category = "newHomework",
                            title = title,
                            body = body,
                            subject = subject,
                            isExplicit = mommyExplicitOn,
                        )
                        title = transformed.first
                        body = transformed.second
                    }
                    KretaNotificationDispatcher.markNotified(prefs, acctKey, "homework", key)
                    val payload = KretaNotificationDispatcher.buildDeepLinkPayloadJson(
                        type = "homework",
                        id = key,
                        date = dueRaw.take(10),
                    )
                    KretaNotificationDispatcher.showNotification(
                        applicationContext,
                        KretaNotificationDispatcher.stableNotificationId("homework", key),
                        "newHomework",
                        title,
                        body,
                        payloadJson = payload,
                    )
                }
            }
        } else {
            currentHomeworks.addAll(prevHomeworks)
        }

        if (lessonsArr != null &&
            lessonsArr.length() > 0 &&
            (TintaLiveLessonResolver.isLiveActivityEnabled(applicationContext) ||
                TintaWidgetRenderer.hasAnyActiveWidgets(applicationContext))
        ) {
            TintaLiveLessonResolver.saveLessonsFromKretaApiJson(applicationContext, lessonsArr)
            TintaLiveTickReceiver.refreshAndSchedule(applicationContext)
        }

        val mergedSnapshot = JSONObject().apply {
            put("initialized", true)
            put("omissionsInitialized", omissionsInitialized || omissionsArr != null)
            put("messagesInitialized", messagesInitialized || messagesArr != null)
            put("homeworksInitialized", homeworksInitialized || homeworksArr != null)
            put("gradeIds", setToJsonArray(prevGrades + currentGrades))
            put("testIds", setToJsonArray(prevTests + currentTests))
            put("homeworkIds", setToJsonArray(prevHomeworks + currentHomeworks))
            put("cancelledLessonIds", setToJsonArray(prevCancelled + currentCancelled))
            put(
                "substitutedLessonIds",
                setToJsonArray(
                    prevSubstituted.filterNot { it.lowercase(Locale.ROOT).endsWith("::null") }.toSet() +
                        currentSubstituted,
                ),
            )
            put("lateArrivalIds", setToJsonArray(prevLate + currentLate))
            put("absenceIds", setToJsonArray(prevAbsence + currentAbsence))
            put("messageIds", setToJsonArray(prevMessages + currentMessages))
        }
        snapshotsRoot.put(acctKey, mergedSnapshot)
        prefs.edit().putString(KEY_NOTIFICATION_SNAPSHOT, snapshotsRoot.toString()).apply()

        return Result.success()
    }

    private fun loadSession(prefs: android.content.SharedPreferences): SessionData? {
        val rawBackup = prefs.getString(KEY_SESSION_BACKUP, null)
        if (!rawBackup.isNullOrBlank()) {
            val parsed = runCatching {
                val obj = JSONObject(rawBackup)
                SessionData(
                    accessToken = obj.optString("accessToken", "").trim(),
                    refreshToken = obj.optString("refreshToken", "").trim(),
                    idToken = obj.optString("idToken", ""),
                    instituteCode = obj.optString("instituteCode", "").trim(),
                    userName = obj.optString("userName", "").trim(),
                    expiresAtMs = parseIsoDate(obj.optString("expiresAt", "")) ?: 0L,
                )
            }.getOrNull()
            if (parsed != null && parsed.refreshToken.isNotEmpty() && parsed.instituteCode.isNotEmpty()) {
                return parsed
            }
        }

        val wearCached = WearSessionBridge.loadCachedSession(applicationContext) ?: return null
        return SessionData(
            accessToken = wearCached.accessToken,
            refreshToken = wearCached.refreshToken,
            idToken = wearCached.idToken,
            instituteCode = wearCached.instituteCode,
            userName = wearCached.userName,
            expiresAtMs = wearCached.expiresAtMs,
        )
    }

    private fun refreshSession(
        prefs: android.content.SharedPreferences,
        current: SessionData,
    ): SessionData? {
        return runCatching {
            val conn = (URL(KretaSharedConfig.TOKEN_ENDPOINT).openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = 10_000
                readTimeout = 10_000
                doOutput = true
                setRequestProperty("Content-Type", "application/x-www-form-urlencoded; charset=UTF-8")
                setRequestProperty("User-Agent", KretaSharedConfig.USER_AGENT)
            }
            val body = "grant_type=refresh_token" +
                "&refresh_token=${URLEncoder.encode(current.refreshToken, "UTF-8")}" +
                "&client_id=${URLEncoder.encode(KretaSharedConfig.CLIENT_ID_IOS, "UTF-8")}"
            conn.outputStream.use { it.write(body.toByteArray(Charsets.UTF_8)) }

            if (conn.responseCode != 200) return null
            val respText = conn.inputStream.bufferedReader().use(BufferedReader::readText)
            val json = JSONObject(respText)
            val newAccess = json.optString("access_token", "").trim()
            val newRefresh = json.optString("refresh_token", "").trim().ifEmpty { current.refreshToken }
            val newId = json.optString("id_token", "").ifEmpty { current.idToken }
            val expiresIn = json.optLong("expires_in", 1800L)
            if (newAccess.isEmpty()) return null

            val newExpiresMs = System.currentTimeMillis() + expiresIn * 1000L
            val updated = current.copy(
                accessToken = newAccess,
                refreshToken = newRefresh,
                idToken = newId,
                expiresAtMs = newExpiresMs,
            )
            val isoFmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).apply {
                timeZone = TimeZone.getTimeZone("UTC")
            }
            val isoExpiresAt = isoFmt.format(Date(updated.expiresAtMs))
            val backupJson = JSONObject().apply {
                put("accessToken", updated.accessToken)
                put("refreshToken", updated.refreshToken)
                put("idToken", updated.idToken)
                put("instituteCode", updated.instituteCode)
                put("userName", updated.userName)
                put("expiresAt", isoExpiresAt)
            }.toString()
            val editor = prefs.edit().putString(KEY_SESSION_BACKUP, backupJson)
            syncRotatedTokenIntoSavedAccounts(prefs, editor, updated, isoExpiresAt)
            editor.apply()
            WearSessionBridge.loadCachedSession(applicationContext)?.let { cachedWear ->
                WearSessionBridge.cacheSession(
                    applicationContext,
                    cachedWear.copy(
                        accessToken = updated.accessToken,
                        refreshToken = updated.refreshToken,
                        idToken = updated.idToken,
                        expiresAtMs = updated.expiresAtMs,
                    ),
                )
            }
            updated
        }.getOrNull()
    }

    private fun syncRotatedTokenIntoSavedAccounts(
        prefs: android.content.SharedPreferences,
        editor: android.content.SharedPreferences.Editor,
        updated: SessionData,
        isoExpiresAt: String,
    ) {
        runCatching {
            val raw = prefs.getString("flutter.kreta_saved_accounts_v1", null) ?: return
            if (raw.isBlank()) return
            val arr = JSONArray(raw)
            val targetKey = "${updated.instituteCode.trim()}|${updated.userName.ifBlank { "default" }.trim()}"
            var changed = false
            for (i in 0 until arr.length()) {
                val obj = arr.optJSONObject(i) ?: continue
                val key = obj.optString("accountKey", "").trim()
                val inst = obj.optString("instituteCode", "").trim()
                val user = obj.optString("userName", "default").ifBlank { "default" }.trim()
                if (key == targetKey || "$inst|$user" == targetKey) {
                    obj.put("accessToken", updated.accessToken)
                    obj.put("refreshToken", updated.refreshToken)
                    obj.put("idToken", updated.idToken)
                    obj.put("expiresAt", isoExpiresAt)
                    changed = true
                }
            }
            if (changed) {
                editor.putString("flutter.kreta_saved_accounts_v1", arr.toString())
            }
        }
    }

    private fun fetchJsonArray(urlStr: String, accessToken: String): JSONArray? {
        return runCatching {
            val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 10_000
                readTimeout = 10_000
                setRequestProperty("Accept", "application/json, */*")
                setRequestProperty("User-Agent", KretaSharedConfig.USER_AGENT)
                setRequestProperty("Authorization", "Bearer $accessToken")
                setRequestProperty("apiKey", KretaSharedConfig.API_KEY)
            }
            if (conn.responseCode != 200) return null
            val text = conn.inputStream.bufferedReader().use(BufferedReader::readText).trim()
            if (text.isEmpty()) return JSONArray()
            JSONArray(text)
        }.getOrNull()
    }

    private fun fetchEugyintezesJsonArray(urlStr: String, accessToken: String): JSONArray? {
        return runCatching {
            val conn = (URL(urlStr).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 10_000
                readTimeout = 10_000
                setRequestProperty("Accept", "application/json, text/plain, */*")
                setRequestProperty("User-Agent", KretaSharedConfig.USER_AGENT)
                setRequestProperty("Authorization", "Bearer $accessToken")
            }
            if (conn.responseCode != 200) return null
            val text = conn.inputStream.bufferedReader().use(BufferedReader::readText).trim()
            if (text.isEmpty()) return JSONArray()
            if (text.startsWith("[")) {
                JSONArray(text)
            } else {
                val obj = JSONObject(text)
                obj.optJSONArray("data") ?: obj.optJSONArray("items")
            }
        }.getOrNull()
    }

    private fun stripHtmlAndTruncate(raw: String, maxLen: Int = 110): String {
        val cleaned = raw
            .replace(Regex("<br\\s*/?>", RegexOption.IGNORE_CASE), " ")
            .replace(Regex("</p>", RegexOption.IGNORE_CASE), " ")
            .replace(Regex("<[^>]*>"), " ")
            .replace("&nbsp;", " ")
            .replace("&amp;", "&")
            .replace("&quot;", "\"")
            .replace(Regex("\\s+"), " ")
            .trim()
        return if (cleaned.length <= maxLen) cleaned else cleaned.take(maxLen - 3).trim() + "..."
    }

    private fun parseIsoDate(raw: String): Long? {
        if (raw.isBlank()) return null
        val patterns = listOf(
            "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",
            "yyyy-MM-dd'T'HH:mm:ss'Z'",
            "yyyy-MM-dd'T'HH:mm:ssXXX",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd",
        )
        for (p in patterns) {
            val fmt = SimpleDateFormat(p, Locale.US)
            if (p.endsWith("'Z'")) {
                fmt.timeZone = TimeZone.getTimeZone("UTC")
            }
            val parsed = runCatching { fmt.parse(raw)?.time }.getOrNull()
            if (parsed != null) return parsed
        }
        return null
    }

    private fun parseAndFormatDate(raw: String, outFmt: SimpleDateFormat): String {
        val ms = parseIsoDate(raw) ?: return ""
        return outFmt.format(Date(ms))
    }

    private fun jsonArrayToSet(arr: JSONArray?): Set<String> {
        if (arr == null) return emptySet()
        val set = mutableSetOf<String>()
        for (i in 0 until arr.length()) {
            val s = arr.optString(i).trim()
            if (s.isNotEmpty()) set.add(s)
        }
        return set
    }

    private fun JSONObject.optCleanString(key: String): String {
        if (isNull(key)) return ""
        val raw = optString(key, "").trim()
        return if (raw.equals("null", ignoreCase = true) ||
            raw.equals("undefined", ignoreCase = true)
        ) {
            ""
        } else {
            raw
        }
    }

    private fun isValidSubstituteTeacher(substitute: String, original: String): Boolean {
        val cleanSub = KretaNotificationDispatcher.sanitizeKretaText(substitute)
        if (cleanSub.isEmpty()) return false
        val lower = cleanSub.lowercase(Locale.ROOT)
        if (lower == "n/a" || cleanSub == "-" || cleanSub == "\u2014") return false
        val cleanOrig = KretaNotificationDispatcher.sanitizeKretaText(original)
        if (cleanOrig.isNotEmpty() && cleanOrig.equals(cleanSub, ignoreCase = true)) return false
        return true
    }

    private fun fnv1a32Hex(input: String): String {
        var hash = 0x811c9dc5u
        for (ch in input) {
            hash = hash xor (ch.code and 0xff).toUInt()
            hash *= 0x01000193u
        }
        return hash.toString(16).padStart(8, '0')
    }

    private fun setToJsonArray(set: Set<String>): JSONArray {
        val arr = JSONArray()
        set.sorted().forEach { arr.put(it) }
        return arr
    }
}
