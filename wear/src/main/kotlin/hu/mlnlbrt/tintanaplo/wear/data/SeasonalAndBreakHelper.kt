package hu.mlnlbrt.tintanaplo.wear.data

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.temporal.ChronoUnit

data class WearSchoolBreakWindow(
    val name: String,
    val startDate: LocalDate,
    val endDate: LocalDate,
)

data class WearActiveBreakInfo(
    val name: String,
    val startDate: LocalDate,
    val endDate: LocalDate,
    val daysRemaining: Int,
    val nextSchoolDay: LocalDate,
)

data class WearUpcomingBreakInfo(
    val name: String,
    val startDate: LocalDate,
    val endDate: LocalDate,
    val daysUntilStart: Int,
)

data class WearHolidayGreeting(
    val id: String,
    val badgeLabel: String,
    val title: String,
    val subtitle: String,
    val accentColorHex: Long,
)

object SeasonalAndBreakHelper {

    /**
     * Returns true from December 31 through the end of the 1st week of January
     * (January 7 inclusive).
     */
    fun isNewYearFireworksSeason(date: LocalDate = LocalDate.now()): Boolean =
        (date.monthValue == 12 && date.dayOfMonth == 31) ||
            (date.monthValue == 1 && date.dayOfMonth <= 7)

    fun resolveHolidayGreeting(date: LocalDate = LocalDate.now()): WearHolidayGreeting? =
        when {
            date.monthValue == 12 && date.dayOfMonth in 24..26 -> WearHolidayGreeting(
                id = "christmas",
                badgeLabel = "KARÁCSONY",
                title = "Boldog karácsonyt!",
                subtitle = "Békés, meghitt ünnepeket!",
                accentColorHex = 0xFFD93848,
            )
            (date.monthValue == 12 && date.dayOfMonth == 31) ||
                (date.monthValue == 1 && date.dayOfMonth == 1) -> WearHolidayGreeting(
                id = "new_year",
                badgeLabel = if (date.monthValue == 12) "SZILVESZTER" else "ÚJÉV",
                title = "Boldog új évet!",
                subtitle = "Sikerekben és ötösökben gazdag boldog új évet kíván a Tinta Napló csapata!",
                accentColorHex = 0xFFF59E0B,
            )
            date.monthValue == 3 && date.dayOfMonth == 15 -> WearHolidayGreeting(
                id = "march_15",
                badgeLabel = "NEMZETI ÜNNEP",
                title = "Kellemes ünnepeket!",
                subtitle = "Március 15.",
                accentColorHex = 0xFF10B981,
            )
            date.monthValue == 5 && date.dayOfMonth == 1 -> WearHolidayGreeting(
                id = "may_1",
                badgeLabel = "ÜNNEPNAP",
                title = "Kellemes ünnepeket!",
                subtitle = "A munka ünnepe",
                accentColorHex = 0xFFF59E0B,
            )
            date.monthValue == 8 && date.dayOfMonth == 20 -> WearHolidayGreeting(
                id = "aug_20",
                badgeLabel = "NEMZETI ÜNNEP",
                title = "Kellemes ünnepeket!",
                subtitle = "Államalapítás ünnepe",
                accentColorHex = 0xFFEF4444,
            )
            date.monthValue == 10 && date.dayOfMonth == 23 -> WearHolidayGreeting(
                id = "oct_23",
                badgeLabel = "NEMZETI ÜNNEP",
                title = "Kellemes ünnepeket!",
                subtitle = "Október 23.",
                accentColorHex = 0xFF10B981,
            )
            date.monthValue == 11 && date.dayOfMonth == 1 -> WearHolidayGreeting(
                id = "nov_1",
                badgeLabel = "ÜNNEPNAP",
                title = "Kellemes ünnepeket!",
                subtitle = "Mindenszentek",
                accentColorHex = 0xFF8B5CF6,
            )
            else -> null
        }

    fun resolveSchoolYearStart(date: LocalDate): Int =
        if (date.monthValue >= 9) date.year else date.year - 1

    private fun breaksForSchoolYear(startYear: Int): List<WearSchoolBreakWindow> =
        when (startYear) {
            2025 -> listOf(
                WearSchoolBreakWindow("Őszi szünet", LocalDate.of(2025, 10, 23), LocalDate.of(2025, 11, 2)),
                WearSchoolBreakWindow("Téli szünet", LocalDate.of(2025, 12, 20), LocalDate.of(2026, 1, 4)),
                WearSchoolBreakWindow("Tavaszi szünet", LocalDate.of(2026, 4, 2), LocalDate.of(2026, 4, 12)),
                WearSchoolBreakWindow("Nyári szünet", LocalDate.of(2026, 6, 20), LocalDate.of(2026, 8, 31)),
            )
            2026 -> listOf(
                WearSchoolBreakWindow("Őszi szünet", LocalDate.of(2026, 10, 24), LocalDate.of(2026, 11, 1)),
                WearSchoolBreakWindow("Téli szünet", LocalDate.of(2026, 12, 19), LocalDate.of(2027, 1, 3)),
                WearSchoolBreakWindow("Tavaszi szünet", LocalDate.of(2027, 3, 25), LocalDate.of(2027, 4, 4)),
                WearSchoolBreakWindow("Nyári szünet", LocalDate.of(2027, 6, 19), LocalDate.of(2027, 8, 31)),
            )
            else -> listOf(
                WearSchoolBreakWindow("Őszi szünet", LocalDate.of(startYear, 10, 23), LocalDate.of(startYear, 11, 1)),
                WearSchoolBreakWindow("Téli szünet", LocalDate.of(startYear, 12, 21), LocalDate.of(startYear + 1, 1, 3)),
                WearSchoolBreakWindow("Tavaszi szünet", LocalDate.of(startYear + 1, 4, 1), LocalDate.of(startYear + 1, 4, 10)),
                WearSchoolBreakWindow("Nyári szünet", LocalDate.of(startYear + 1, 6, 20), LocalDate.of(startYear + 1, 8, 31)),
            )
        }

    private fun allKnownBreaksAround(date: LocalDate): List<WearSchoolBreakWindow> {
        val sy = resolveSchoolYearStart(date)
        return breaksForSchoolYear(sy) + breaksForSchoolYear(sy + 1)
    }

    private fun nextSchoolDayAfter(endDate: LocalDate, windows: List<WearSchoolBreakWindow>): LocalDate {
        var candidate = endDate.plusDays(1)
        repeat(30) {
            val weekend = candidate.dayOfWeek == DayOfWeek.SATURDAY || candidate.dayOfWeek == DayOfWeek.SUNDAY
            val inBreak = windows.any { !candidate.isBefore(it.startDate) && !candidate.isAfter(it.endDate) }
            if (!weekend && !inBreak) return candidate
            candidate = candidate.plusDays(1)
        }
        return candidate
    }

    /**
     * Resolves the school break active on [date], computing remaining days
     * accurately relative to [referenceDate] when today falls inside the break.
     */
    fun resolveActiveBreak(
        date: LocalDate = LocalDate.now(),
        referenceDate: LocalDate = date,
    ): WearActiveBreakInfo? {
        val windows = allKnownBreaksAround(date)
        val match = windows.firstOrNull { !date.isBefore(it.startDate) && !date.isAfter(it.endDate) }
            ?: return null
        val refInside = !referenceDate.isBefore(match.startDate) && !referenceDate.isAfter(match.endDate)
        val countFrom = if (refInside) referenceDate else date
        val daysRemaining = (ChronoUnit.DAYS.between(countFrom, match.endDate).toInt() + 1).coerceIn(1, 365)
        return WearActiveBreakInfo(
            name = match.name,
            startDate = match.startDate,
            endDate = match.endDate,
            daysRemaining = daysRemaining,
            nextSchoolDay = nextSchoolDayAfter(match.endDate, windows),
        )
    }

    /**
     * Resolves the nearest upcoming school break starting strictly after [date].
     */
    fun resolveUpcomingBreak(date: LocalDate = LocalDate.now()): WearUpcomingBreakInfo? {
        val windows = allKnownBreaksAround(date)
        val upcoming = windows
            .mapNotNull { w ->
                val days = ChronoUnit.DAYS.between(date, w.startDate).toInt()
                if (days > 0) w to days else null
            }
            .minByOrNull { it.second }
            ?: return null
        return WearUpcomingBreakInfo(
            name = upcoming.first.name,
            startDate = upcoming.first.startDate,
            endDate = upcoming.first.endDate,
            daysUntilStart = upcoming.second,
        )
    }
}
