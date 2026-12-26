package com.farfarfun.funread.data.dao

import com.farfarfun.funread.data.AppDatabase
import com.farfarfun.funread.data.entities.Server
import kotlinx.coroutines.flow.Flow

interface ServerDao {
    val database: AppDatabase

    fun observeAll(): Flow<List<Server>> = database.observe("servers") { database.rows("Server.observeAll", read = Row::readServer) }

    val all: List<Server> get() = database.rows("Server.all", read = Row::readServer)

    fun get(id: Long): Server? = database.first("Server.get", id, read = Row::readServer)

    fun insert(vararg server: Server) { database.batch("servers.insert", server, ::bindServer) }

    fun update(vararg server: Server) { database.batch("servers.updateReplace", server, ::bindServer) }

    fun delete(vararg server: Server) { database.batch("servers.delete", server) { arrayOf(it.id) } }

    fun delete(id: Long) { database.execute("Server.delete", id) }

    fun deleteDefault() { database.execute("Server.deleteDefault") }
}
