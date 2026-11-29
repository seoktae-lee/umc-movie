package com.umc.movie.service;

import com.umc.movie.dto.CreateRatingRequest;
import com.umc.movie.dto.FavoriteResponse;
import com.umc.movie.dto.MovieRecordRequest;
import com.umc.movie.dto.MovieRecordResponse;
import com.umc.movie.dto.RatingResponse;
import com.umc.movie.entity.Favorite;
import com.umc.movie.entity.Member;
import com.umc.movie.entity.Rating;
import com.umc.movie.exception.ApiException;
import com.umc.movie.repository.FavoriteRepository;
import com.umc.movie.repository.MemberRepository;
import com.umc.movie.repository.RatingRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Nested;
import org.junit.jupiter.api.DisplayName;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.HttpStatus;
import org.springframework.test.util.ReflectionTestUtils;
import org.springframework.transaction.annotation.Transactional;

import java.lang.reflect.Method;
import java.time.LocalDateTime;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyLong;
import static org.mockito.BDDMockito.given;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;

@ExtendWith(MockitoExtension.class)
class MovieRecordServiceTest {

    private static final LocalDateTime AT = LocalDateTime.of(2026, 9, 6, 21, 10);

    @Mock
    RatingService ratingService;

    @Mock
    FavoriteService favoriteService;

    @Mock
    MemberRepository memberRepository;

    @Mock
    RatingRepository ratingRepository;

    @Mock
    FavoriteRepository favoriteRepository;

    @InjectMocks
    MovieRecordService movieRecordService;

    @BeforeEach
    void legacyPathByDefault() {
        // 아래 기존 테스트들은 개선 전 경로(서비스별 사전 검사)를 검증한다. 개선 후 경로는 LeanWrite에서 본다.
        ReflectionTestUtils.setField(movieRecordService, "leanWrite", false);
    }

    private final RatingResponse rating = new RatingResponse(3L, 238L, 5, "다시 보고 싶은 영화입니다.", AT, AT);

    @Test
    @DisplayName("addToFavorites가 true면 평점과 즐겨찾기를 모두 저장한다")
    void both() {
        given(ratingService.create(anyLong(), any(CreateRatingRequest.class))).willReturn(rating);
        given(favoriteService.create(1L, 238L)).willReturn(new FavoriteResponse(2L, 238L, AT));

        MovieRecordResponse response = movieRecordService.save(1L, new MovieRecordRequest(238L, 5, "좋다", true));

        assertThat(response.rating().ratingId()).isEqualTo(3L);
        assertThat(response.favorite().favoriteId()).isEqualTo(2L);
    }

    @Test
    @DisplayName("addToFavorites가 false면 평점만 저장하고 favorite은 null")
    void ratingOnly() {
        given(ratingService.create(anyLong(), any(CreateRatingRequest.class))).willReturn(rating);

        MovieRecordResponse response = movieRecordService.save(1L, new MovieRecordRequest(238L, 5, "좋다", false));

        assertThat(response.favorite()).isNull();
        verify(favoriteService, never()).create(anyLong(), anyLong());
    }

    @Test
    @DisplayName("즐겨찾기 저장이 실패하면 예외가 그대로 올라가 바깥 트랜잭션이 롤백된다")
    void favoriteFailurePropagates() {
        given(ratingService.create(anyLong(), any(CreateRatingRequest.class))).willReturn(rating);
        given(favoriteService.create(1L, 238L))
                .willThrow(new ApiException(HttpStatus.CONFLICT, "FAVORITE409_1", "이미 즐겨찾기한 영화입니다."));

        assertThatThrownBy(() -> movieRecordService.save(1L, new MovieRecordRequest(238L, 5, "좋다", true)))
                .isInstanceOf(ApiException.class)
                .extracting("code").isEqualTo("FAVORITE409_1");
    }

    @Test
    @DisplayName("save()는 하나의 @Transactional 안에서 실행된다")
    void isTransactional() throws NoSuchMethodException {
        Method save = MovieRecordService.class.getMethod("save", Long.class, MovieRecordRequest.class);

        assertThat(save.isAnnotationPresent(Transactional.class)).isTrue();
    }

    @Nested
    @DisplayName("lean-write(Infra 3주차): 회원 조회·중복 확인 없이 제약에 맡긴다")
    class LeanWrite {

        private final Member memberRef = mock(Member.class);

        @BeforeEach
        void lean() {
            ReflectionTestUtils.setField(movieRecordService, "leanWrite", true);
            given(memberRepository.getReferenceById(1L)).willReturn(memberRef);
        }

        @Test
        @DisplayName("회원을 SELECT하지 않고(getReferenceById) 평점·즐겨찾기 INSERT만 한다")
        void savesWithoutPreChecks() {
            given(ratingRepository.save(any(Rating.class))).willAnswer(inv -> inv.getArgument(0));
            given(favoriteRepository.save(any(Favorite.class))).willAnswer(inv -> inv.getArgument(0));

            MovieRecordResponse response = movieRecordService.save(1L, new MovieRecordRequest(238L, 5, "좋다", true));

            assertThat(response.rating().movieId()).isEqualTo(238L);
            assertThat(response.favorite().movieId()).isEqualTo(238L);
            verify(memberRepository, never()).findById(anyLong());
            verify(ratingRepository, never()).existsByMember_MemberIdAndMovieId(anyLong(), anyLong());
            verify(favoriteRepository, never()).existsByMember_MemberIdAndMovieId(anyLong(), anyLong());
            verify(ratingService, never()).create(anyLong(), any(CreateRatingRequest.class));
        }

        @Test
        @DisplayName("addToFavorites가 false면 즐겨찾기를 저장하지 않는다")
        void ratingOnly() {
            given(ratingRepository.save(any(Rating.class))).willAnswer(inv -> inv.getArgument(0));

            MovieRecordResponse response = movieRecordService.save(1L, new MovieRecordRequest(238L, 5, "좋다", false));

            assertThat(response.favorite()).isNull();
            verify(favoriteRepository, never()).save(any(Favorite.class));
        }

        @Test
        @DisplayName("평점 UNIQUE 위반은 RATING409_1로 바꾼다")
        void ratingDuplicate() {
            given(ratingRepository.save(any(Rating.class))).willThrow(violation(
                    "Duplicate entry '1-238' for key 'rating.uk_rating_member_movie'"));

            assertThatThrownBy(() -> movieRecordService.save(1L, new MovieRecordRequest(238L, 5, "좋다", true)))
                    .isInstanceOf(ApiException.class)
                    .extracting("code").isEqualTo("RATING409_1");
        }

        @Test
        @DisplayName("즐겨찾기 UNIQUE 위반은 FAVORITE409_1로 바꿔 트랜잭션 전체를 롤백시킨다")
        void favoriteDuplicate() {
            given(ratingRepository.save(any(Rating.class))).willAnswer(inv -> inv.getArgument(0));
            given(favoriteRepository.save(any(Favorite.class))).willThrow(violation(
                    "Duplicate entry '1-238' for key 'favorite.uk_favorite_member_movie'"));

            assertThatThrownBy(() -> movieRecordService.save(1L, new MovieRecordRequest(238L, 5, "좋다", true)))
                    .isInstanceOf(ApiException.class)
                    .extracting("code").isEqualTo("FAVORITE409_1");
        }

        @Test
        @DisplayName("없는 회원(FK 위반)은 MEMBER404_1로 바꾼다")
        void memberMissing() {
            given(ratingRepository.save(any(Rating.class))).willThrow(violation(
                    "Cannot add or update a child row: a foreign key constraint fails (`umc_movie`.`rating`, "
                            + "CONSTRAINT `rating_ibfk_1` FOREIGN KEY (`member_id`) REFERENCES `member` (`member_id`))"));

            assertThatThrownBy(() -> movieRecordService.save(1L, new MovieRecordRequest(238L, 5, "좋다", true)))
                    .isInstanceOf(ApiException.class)
                    .extracting("status", "code").containsExactly(HttpStatus.NOT_FOUND, "MEMBER404_1");
        }

        private DataIntegrityViolationException violation(String message) {
            return new DataIntegrityViolationException("constraint", new java.sql.SQLException(message));
        }
    }
}
