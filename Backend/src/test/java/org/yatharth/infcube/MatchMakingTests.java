package org.yatharth.infcube;

import org.junit.jupiter.api.BeforeEach;
import org.springframework.boot.test.context.SpringBootTest;
import org.junit.jupiter.api.Test;
import org.springframework.web.socket.WebSocketSession;
import org.yatharth.infcube.game.*;
import org.yatharth.infcube.model.game.Match;
import org.yatharth.infcube.service.MatchService;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;

class MatchMakingTests {
    
    private MatchService matchService;

    @BeforeEach
    void Setup(){
        matchService = new MatchService(
                new MatchStore(),
                new MatchMakingQueue(),
                new PlayerRegistry(),
                new SessionRegistry(),
                new PathGenerator()
        );
    }

    WebSocketSession generateSession(String id){
        WebSocketSession session = mock(WebSocketSession.class);
        when(session.getId()).thenReturn(id);
        return session;
    }

    @Test
    void threadSafe(){
        WebSocketSession p1 = generateSession("p1");
        WebSocketSession p2 = generateSession("p2");

        Thread thread1 = new Thread(() -> {
            assertNull(matchService.queuePlayer(p1));
        });
        Thread thread2 = new Thread(() -> {
            assertNotNull(matchService.queuePlayer(p2));
        });

        thread1.start();
        thread2.start();
    }

    @Test
    void onePlayerQueue(){
        WebSocketSession player1 = generateSession("p1");
        assertNull(matchService.queuePlayer(player1));
    }

    @Test
    void twoPlayerQueue(){
        WebSocketSession player1 = generateSession("p1");
        WebSocketSession player2 = generateSession("p2");
        matchService.queuePlayer(player1);
        Match match = matchService.queuePlayer(player2);
        assertNotNull(match);
        assertEquals(player1.getId(), match.getPlayer1().getSessionId());
        assertEquals(player2.getId(), match.getPlayer2().getSessionId());
    }

    @Test
    void samePlayerJoinsAgain(){
        WebSocketSession player1 = generateSession("p1");
        matchService.queuePlayer(player1);
        Match match = matchService.queuePlayer(player1);
        assertNull(match);
    }

    @Test
    void playerJoinsAndLeaves(){
        WebSocketSession player1 = generateSession("p1");
        matchService.queuePlayer(player1);
        matchService.removePlayer(player1);

        WebSocketSession player2 = generateSession("p2");
        Match match = matchService.queuePlayer(player2);
        assertNull(match);
    }
}
