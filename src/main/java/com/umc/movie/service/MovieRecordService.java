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
import lombok.RequiredArgsConstructor;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

/**
 * "평점을 남기고 즐겨찾기에도 넣기"라는 한 가지 사용자 행동을 처리하는 전용 Service.
 *
 * 바깥 트랜잭션 하나 안에서 평점과 즐겨찾기를 저장하므로 하나라도 실패하면 둘 다 롤백된다.
 *
 * Infra 3주차: 이 요청은 커넥션을 쥔 채 SQL을 7번 주고받았다.
 * (회원 조회 → 평점 중복 확인 → 평점 INSERT → 시각 재조회 → 즐겨찾기 중복 확인 → 즐겨찾기 INSERT → 시각 재조회)
 * 회원 조회와 두 번의 중복 확인은 DB의 FK·UNIQUE 제약이 이미 막아 주므로 생략하고 4번으로 줄인다.
 * 제약 위반은 기존과 같은 code(MEMBER404_1·RATING409_1·FAVORITE409_1)로 바꿔 응답한다.
 * 개선 전 경로와 비교 측정할 수 있도록 app.movie-record.lean-write=false로 되돌릴 수 있다.
 */
@Service
@RequiredArgsConstructor
public class MovieRecordService {

    private final RatingService ratingService;
    private final FavoriteService favoriteService;
    private final MemberRepository memberRepository;
    private final RatingRepository ratingRepository;
    private final FavoriteRepository favoriteRepository;

    @Value("${app.movie-record.lean-write:true}")
    private boolean leanWrite = true;

    @Transactional
    public MovieRecordResponse save(Long memberId, MovieRecordRequest request) {
        return leanWrite ? saveLean(memberId, request) : saveChecked(memberId, request);
    }

    /** 개선 전 경로. 서비스마다 회원 조회와 중복 확인을 먼저 한다. */
    private MovieRecordResponse saveChecked(Long memberId, MovieRecordRequest request) {
        RatingResponse rating = ratingService.create(memberId,
                new CreateRatingRequest(request.movieId(), request.score(), request.comment()));

        FavoriteResponse favorite = null;
        if (request.addToFavorites()) {
            favorite = favoriteService.create(memberId, request.movieId());
        }
        return new MovieRecordResponse(rating, favorite);
    }

    /** 개선 후 경로. 회원은 읽지 않고 FK 값만 넘기며, 중복은 UNIQUE 제약에 맡긴다. */
    private MovieRecordResponse saveLean(Long memberId, MovieRecordRequest request) {
        Member member = memberRepository.getReferenceById(memberId); // SELECT 없이 프록시만 만든다
        try {
            Rating rating = ratingRepository.save(Rating.builder()
                    .member(member)
                    .movieId(request.movieId())
                    .score(request.score())
                    .comment(request.comment())
                    .build());

            FavoriteResponse favorite = null;
            if (request.addToFavorites()) {
                favorite = FavoriteResponse.from(favoriteRepository.save(
                        Favorite.builder().member(member).movieId(request.movieId()).build()));
            }
            return new MovieRecordResponse(RatingResponse.from(rating), favorite);
        } catch (DataIntegrityViolationException exception) {
            throw translate(exception);
        }
    }

    static RuntimeException translate(DataIntegrityViolationException exception) {
        String cause = String.valueOf(exception.getMostSpecificCause().getMessage());
        if (cause.contains("uk_rating_member_movie")) {
            return new ApiException(HttpStatus.CONFLICT, "RATING409_1", "이미 이 영화에 평점을 남기셨습니다.");
        }
        if (cause.contains("uk_favorite_member_movie")) {
            return new ApiException(HttpStatus.CONFLICT, "FAVORITE409_1", "이미 즐겨찾기한 영화입니다.");
        }
        if (cause.contains("foreign key constraint fails") && cause.contains("`member_id`")) {
            return new ApiException(HttpStatus.NOT_FOUND, "MEMBER404_1", "해당 회원을 찾을 수 없습니다.");
        }
        return exception;
    }
}
