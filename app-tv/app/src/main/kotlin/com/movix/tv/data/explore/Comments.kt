package com.movix.tv.data.explore

import com.movix.tv.data.local.Library
import com.movix.tv.data.movix.MovixApi
import com.movix.tv.data.tmdb.MediaType
import java.io.IOException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject

/** Commentaire d'un membre, ou réponse (`commentsRoutes.js`) ; écrire demande la vérification du site, absente ici. */
data class Comment(
    val id: Int,
    val author: String,
    val avatar: String?,
    val vip: Boolean,
    val admin: Boolean,
    val spoiler: Boolean,
    val text: String,
    val likes: Int,
    val replies: Int,
    /** En millisecondes. */
    val at: Long,
) {
    companion object {
        private fun text(e: JsonElement?) = (e as? JsonPrimitive)?.takeIf { it.isString }?.content?.trim().orEmpty()
        private fun number(e: JsonElement?) = (e as? JsonPrimitive)?.contentOrNull?.toDoubleOrNull()?.toLong() ?: 0

        /** `null` : illisible ou vide. */
        fun of(r: JsonObject): Comment? = Comment(
            id = number(r["id"]).toInt().takeIf { it != 0 } ?: return null,
            author = text(r["username"]),
            avatar = SharedList.avatar(r["avatar"]),
            vip = number(r["is_vip"]) == 1L,
            admin = number(r["is_admin"]) == 1L,
            spoiler = number(r["is_spoiler"]) == 1L,
            text = text(r["content"]).ifEmpty { return null },
            likes = number(r["reactions"]).toInt(),
            replies = number(r["repliesCount"]).toInt(),
            at = number(r["created_at"]),
        )

        fun all(e: JsonElement?): List<Comment> = (e as? JsonArray).orEmpty().filterIsInstance<JsonObject>().mapNotNull(::of)

        /** Ni pour un profil limité en âge ([ageLimit] `null` : limite inconnue), ni quand ils sont masqués dans les réglages du site. */
        fun shown(values: Map<String, String>, ageLimit: Int?): Boolean = ageLimit == 0 && values[Library.COMMENTS_HIDDEN_KEY] != "true"
    }
}

/** Âge d'un message, comme sur le site (`timeAgo.ts`) ; plus de sept jours : la date elle-même se lit mieux. */
data class TimeAgo(val unit: Unit, val count: Int = 0) {
    enum class Unit { NOW, MINUTES, HOURS, DAYS, DATE }

    companion object {
        fun of(at: Long, now: Long = System.currentTimeMillis()): TimeAgo {
            val minutes = Math.floorDiv(now - at, 60_000L)
            val hours = Math.floorDiv(minutes, 60L)
            val days = Math.floorDiv(hours, 24L)
            return when {
                days > 7 -> TimeAgo(Unit.DATE)
                days > 0 -> TimeAgo(Unit.DAYS, days.toInt())
                hours > 0 -> TimeAgo(Unit.HOURS, hours.toInt())
                minutes > 0 -> TimeAgo(Unit.MINUTES, minutes.toInt())
                else -> TimeAgo(Unit.NOW)
            }
        }
    }
}

class Comments(private val movix: MovixApi, private val json: Json) {
    private suspend fun get(path: String): JsonObject =
        json.parseToJsonElement(movix.getSource(path, mapOf("limit" to "$MAX"))?.body?.ifEmpty { null } ?: throw IOException("$path absent")).jsonObject

    /** Les plus aimés d'abord, et leur nombre total. */
    suspend fun of(type: MediaType, id: Int): Pair<List<Comment>, Int> = get("api/comments/${type.path}/$id").let { r ->
        Comment.all(r["comments"]).let { it to ((r["total"] as? JsonPrimitive)?.contentOrNull?.toIntOrNull() ?: it.size) }
    }

    suspend fun replies(id: Int): List<Comment> = Comment.all(get("api/comments/$id/replies")["replies"])

    private companion object {
        /** Le plus que le serveur donne par page. shortcut: les 50 premiers ; lire la page suivante si des titres en ont souvent plus. */
        const val MAX = 50
    }
}
