package me.nafiulis.golpo

/**
 * Which package installed this app (add-open-distribution task 1.8). Open flavour only
 * (`src/open`); the store flavour has a no-op [InstallSourceChannel] and none of this.
 *
 * API 30 and later ask `getInstallSourceInfo(...).installingPackageName`, older versions
 * `getInstallerPackageName`. Both are passed in, so the choice is testable without a device.
 * Any exception, a null, a blank or an over-long answer is `null` ("not revealed"): nothing
 * is guessed. The raw package name goes to Dart, which maps it to wording.
 */
class InstallerLookup(
    private val sdkInt: Int,
    private val installSourceInfo: (String) -> String?,
    private val legacyInstaller: (String) -> String?,
) {
    fun installerOf(packageName: String): String? {
        val raw = try {
            if (sdkInt >= API_WITH_INSTALL_SOURCE_INFO) installSourceInfo(packageName) else legacyInstaller(packageName)
        } catch (e: Exception) {
            return null
        }
        return raw?.trim()?.takeIf { it.isNotEmpty() && it.length <= MAX_PACKAGE_NAME }
    }

    companion object {
        const val API_WITH_INSTALL_SOURCE_INFO = 30
        const val MAX_PACKAGE_NAME = 255
    }
}
