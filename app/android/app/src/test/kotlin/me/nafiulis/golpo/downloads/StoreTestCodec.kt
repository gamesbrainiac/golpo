package me.nafiulis.golpo.downloads

/** `org.json` is a stub on the JVM: a plain JSON writer and the test reader stand in. */
internal object TestCodec : RequestCodec {
    override fun encode(map: Map<String, Any?>) = write(map).toByteArray(Charsets.UTF_8)

    @Suppress("UNCHECKED_CAST")
    override fun decode(bytes: ByteArray) = TestJson.parse(String(bytes, Charsets.UTF_8)) as Map<String, Any?>

    private fun write(v: Any?): String = when (v) {
        null -> "null"
        is Map<*, *> -> v.entries.joinToString(",", "{", "}") { "${write(it.key.toString())}:${write(it.value)}" }
        is List<*> -> v.joinToString(",", "[", "]") { write(it) }
        is String -> "\"" + v.replace("\\", "\\\\").replace("\"", "\\\"") + "\""
        else -> v.toString()
    }
}

/** No encryption: for tests that are not about it. */
internal object PlainSealer : RequestSealer {
    override fun seal(plain: ByteArray) = plain
    override fun open(sealed: ByteArray) = sealed
}
