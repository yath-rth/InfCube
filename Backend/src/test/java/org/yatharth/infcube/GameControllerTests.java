package org.yatharth.infcube;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.yatharth.infcube.game.*;
import org.yatharth.infcube.service.MatchService;
import tools.jackson.databind.ObjectMapper;

public class GameControllerTests {

    private GameController controller;

    @BeforeEach
    public void setUp() {
        controller = new GameController(
                new ObjectMapper(),
                new MatchService(
                        new MatchStore(),
                        new MatchMakingQueue(),
                        new PlayerRegistry(),
                        new SessionRegistry(),
                        new PathGenerator()
                ),
                new PathGenerator(),
                new SessionRegistry(),
                new MatchStore()
        );
    }

    @Test
    public void testJoin() {
        
    }

}
