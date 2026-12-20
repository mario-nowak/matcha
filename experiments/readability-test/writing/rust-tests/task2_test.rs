// Task 2. The writer's file is included here. `check-rust.sh` sets WRITER_FILE to its absolute path.
include!(env!("WRITER_FILE"));

#[cfg(test)]
mod task2_tests {
    use super::*;

    #[test]
    fn sums_the_x_values_of_the_first_two_points_when_making_corners_from_a_list() {
        let points = vec![Point { x: 1, y: 0 }, Point { x: 2, y: 0 }];

        let corners = corners_of(&points);

        assert_eq!(sum_x(&corners), 3);
        assert!(std::ptr::eq(corners.low, &points[0]));
        assert!(std::ptr::eq(corners.high, &points[1]));
    }

    #[test]
    fn sees_the_new_values_when_making_corners_again_after_the_list_grew() {
        let mut points = vec![Point { x: 1, y: 0 }, Point { x: 2, y: 0 }];
        let corners = corners_of(&points);
        let before = sum_x(&corners);
        points.push(Point { x: 10, y: 0 });
        points[0].x = 4;

        let grown = corners_of(&points);

        assert_eq!(before, 3);
        assert_eq!(sum_x(&grown), 6);
        assert!(std::ptr::eq(grown.low, &points[0]));
        assert_eq!(grown.high.y, 0);
    }
}
