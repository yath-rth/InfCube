package org.yatharth.infcube.game;

import org.springframework.stereotype.Component;
import org.springframework.web.socket.WebSocketSession;
import org.yatharth.infcube.util.WebSocketUtil;

import java.util.concurrent.ArrayBlockingQueue;
import java.util.concurrent.BlockingQueue;

public class PlayerMessageQueue {

    private static final int MAX_MESSAGES = 100;
    private static final String STOP = new String("stop");

    private final BlockingQueue<String> messageQueue = new ArrayBlockingQueue<>(MAX_MESSAGES);
    private final WebSocketSession session;
    private final Thread thread;

    public PlayerMessageQueue(WebSocketSession session) {
        this.session = session;
        this.thread = new Thread(this::sendLoop, "sender-" + session.getId());
        this.thread.setDaemon(true); // don't keep the server alive just for this
        this.thread.start();
    }

    private void sendLoop() {
        try {
            while (true) {
                String message = messageQueue.take(); // waits until there is a message
                if (message == STOP) return;
                WebSocketUtil.safeSend(session, message);
            }
        } catch (InterruptedException e) {
            // stop() was called, so let the thread end
        }
    }

    public void stop(){
        if (!messageQueue.offer(STOP)) thread.interrupt();
    }

    public boolean addMessage(String message){
        return messageQueue.offer(message);
    }

}
