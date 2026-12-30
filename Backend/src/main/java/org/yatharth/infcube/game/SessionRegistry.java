// util/SessionRegistry.java
package org.yatharth.infcube.game;

import org.springframework.stereotype.Component;
import org.springframework.web.socket.WebSocketSession;

import org.yatharth.infcube.util.WebSocketUtil;

import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.stream.Collectors;

@Component
public class SessionRegistry {

    private final Map<String, WebSocketSession> sessions = new ConcurrentHashMap<>();
    private final Map<String, String> sessionToMatch = new ConcurrentHashMap<>();
    private final Map<String, String> userToSession = new ConcurrentHashMap<>();
    private final Map<String, PlayerMessageQueue> messageQueues =
            new ConcurrentHashMap<>();

    public void add(WebSocketSession session) {
        sessions.put(session.getId(), session);
        messageQueues.computeIfAbsent(session.getId(), id -> new PlayerMessageQueue(session));
    }

    public void remove(String sessionId) {
        PlayerMessageQueue queue = messageQueues.remove(sessionId);
        if (queue != null) queue.stop();
        sessions.remove(sessionId);
        sessionToMatch.remove(sessionId);
    }

    public void addMessage(WebSocketSession session, String message){
        if (session == null) return;
        PlayerMessageQueue queue = messageQueues.get(session.getId());
        if (queue == null) return;

        if (!queue.addMessage(message) && messageQueues.remove(session.getId(), queue)) {
            queue.stop();
            new Thread(() -> WebSocketUtil.safeClose(session)).start();
        }
    }

    public void addMessages(List<WebSocketSession> sessions, String message){
        for(WebSocketSession session : sessions){
            addMessage(session, message);
        }
    }

    public List<WebSocketSession> getSessions(List<String> ids) {
        return ids.stream()
                .filter(sessions::containsKey)
                .map(sessions::get)
                .collect(Collectors.toList());
    }

    public WebSocketSession get(String sessionId) {
        return sessions.get(sessionId);
    }

    public List<WebSocketSession> getAll() {
        return sessions.values().stream().toList();
    }

    public void registerMatch(String sessionId, String matchId) {
        sessionToMatch.put(sessionId, matchId);
    }

    public String getMatchId(String sessionId) {
        return sessionToMatch.get(sessionId);
    }
}