package me.nafiulis.golpo

/**
 * What a method-channel handler may hand to `MethodChannel.Result.success`.
 *
 * A Kotlin handler that returns nothing yields `kotlin.Unit`, which Flutter's
 * standard message codec cannot encode: `success(Unit)` throws on the main
 * thread and takes the whole app down (seen on a device at start, when the
 * downloads channel answered `foregrounded`). Such calls answer null.
 */
fun channelReply(answer: Any?): Any? = if (answer is Unit) null else answer
