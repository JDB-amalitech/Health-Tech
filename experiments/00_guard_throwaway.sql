-- Guard included by every experiment: refuse to run anywhere but a throwaway
-- copy whose name ends in _idx. The source (and its test copies) are never touched.
DO $$
BEGIN
    IF current_database() NOT LIKE '%\_idx' THEN
        RAISE EXCEPTION 'experiments run only on a throwaway *_idx copy, not on %', current_database();
    END IF;
END $$;
