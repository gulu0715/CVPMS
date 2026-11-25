package com.example.cvpms

import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertTrue
import org.junit.Test

class ChineseUiTranslationCoverageTest {
    @Test
    fun everySingleArgumentTxCallHasAChineseTranslation() {
        val sourceRoot = listOf(
            File("src/main/java"),
            File("app/src/main/java"),
        ).firstOrNull { it.isDirectory }
        assertTrue("Could not locate Android main Kotlin source directory", sourceRoot != null)

        val pattern = Regex("""\btx\s*\(\s*"((?:\\.|[^"\\])*)"\s*\)""")
        val usedKeys = Files.walk(sourceRoot!!.toPath()).use { paths ->
            paths.filter { Files.isRegularFile(it) && it.fileName.toString().endsWith(".kt") }
                .flatMap { path ->
                    // Files.readString is not exposed by every Android bootclasspath used
                    // for local unit-test compilation. readAllBytes is available at minSdk 26.
                    val source = String(Files.readAllBytes(path), Charsets.UTF_8)
                    pattern.findAll(source).map { it.groupValues[1] }.toList().stream()
                }
                .toList()
                .toSet()
        }

        val missing = usedKeys.filterNot(::hasChineseUiTranslation).sorted()
        assertTrue(
            "Missing Chinese translations for one-argument tx() calls: " + missing.joinToString(),
            missing.isEmpty(),
        )
    }
}
