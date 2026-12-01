/*
===============================================================================
Stored Procedure: Load Silver Layer (Bronze -> Silver)
===============================================================================
Script Purpose:
    This stored procedure performs the ETL (Extract, Transform, Load) process to
    populate the 'silver' schema tables from the 'bronze' schema.
    Actions Performed:
        - Truncates Silver tables.
        - Inserts transformed and cleansed data from Bronze into Silver tables.
Usage Example:
    EXEC Silver.load_silver;
===============================================================================
*/

CREATE OR ALTER PROCEDURE Silver.load_silver AS
BEGIN
	DECLARE @start_time DATETIME, @end_time DATETIME, @batch_start_time DATETIME, @batch_end_time DATETIME;
	BEGIN TRY
		SET @batch_start_time = GETDATE();
		PRINT '======================================================';
		PRINT 'Loading Silver Layer';
		PRINT '======================================================';
	
		PRINT '------------------------------------------------------';
		PRINT 'Loading CRM Tables';
		PRINT '------------------------------------------------------';

		--Loading silver.crm_cust_info
		SET @start_time = GETDATE();
		PRINT '>> Truncating table: silver.crm_cust_info';
		TRUNCATE TABLE silver.crm_cust_info;
		PRINT '>> Inserting Data into: silver.crm_cust_info';
		INSERT INTO Silver.crm_cust_info(
		cst_id, 
		cst_key,
		cst_firstname,
		cst_lastname,
		cst_marital_status,
		cst_gndr,
		cst_create_date
		)

		SELECT
		cst_id, 
		cst_key,
		TRIM(cst_firstname) AS cst_firstname,
		TRIM(cst_lastname) AS cst_lastname,
		CASE WHEN UPPER(TRIM(cst_marital_status)) = 'S' THEN 'Single'
			WHEN UPPER(TRIM(cst_marital_status)) = 'M' THEN 'Married'
			ELSE 'n/a'
		END cst_marital_status,
		CASE WHEN UPPER(TRIM(cst_gndr)) = 'F' THEN 'Female'
			WHEN UPPER(TRIM(cst_gndr)) = 'M' THEN 'Male'
			ELSE 'n/a'
		END cst_gndr,
		cst_create_date
		FROM(
			SELECT
			*,
			ROW_NUMBER() OVER(PARTITION BY CST_ID ORDER BY CST_CREATE_DATE DESC) AS flag_last
			FROM BRONZE.crm_cust_info
			where cst_id is not null
		)t WHERE flag_last = 1;
		SET @end_time = GETDATE();
		PRINT '>> Load Duration: ' + CAST(DATEDIFF(second, @start_time, @end_time) AS NVARCHAR) + 'seconds';
		PRINT '-----------';


		--Loading silver.crm_prd_info
		SET @start_time = GETDATE();
		PRINT '>> Truncating table: silver.crm_prd_info';
		TRUNCATE TABLE silver.crm_prd_info;
		PRINT '>> Inserting Data into: silver.crm_prd_info';
		INSERT INTO Silver.crm_prd_info(
		prd_id,
		cat_id,
		prd_key,
		prd_nm,
		prd_cost,
		prd_line,
		prd_start_dt,
		prd_end_dt
		)


		select prd_id,
		REPLACE(SUBSTRING(prd_key, 1 , 5), '-','_') AS cat_id,  --Extract category ID
		SUBSTRING(prd_key, 7, LEN(prd_key)) AS prd_key,			--Extract product ID
		prd_nm,
		ISNULL(prd_cost, 0) AS prd_cost,
		CASE UPPER(TRIM(prd_line))
			 WHEN 'R' THEN 'Road'
			 WHEN 'M' THEN 'Mountain'
			 WHEN 'S' THEN 'Other Sales'
			 WHEN 'T' THEN 'Touring'
			 ELSE 'n/a'
		END AS prd_line,	--Map product line codes to descriptive values
		CAST(prd_start_dt AS DATE) as prd_start_dt ,
		CAST(
			LEAD(prd_start_dt) OVER(PARTITION BY prd_key ORDER BY prd_start_dt)-1 
			AS DATE
		)AS prd_end_dt		--Calculate end date as one day before the next start date
		from bronze.crm_prd_info;
		SET @end_time = GETDATE();
		PRINT '>> Load Duration: ' + CAST(DATEDIFF(second, @start_time, @end_time) AS NVARCHAR) + 'seconds';
		PRINT '-----------';

		--Loading silver.crm_sales_details
		SET @start_time = GETDATE();
		PRINT '>> Truncating table: silver.crm_sales_details';
		TRUNCATE TABLE silver.crm_sales_details;
		PRINT '>> Inserting Data into: silver.crm_sales_details';
		INSERT INTO Silver.crm_sales_details(
				sls_ord_num,
				sls_prd_key,
				sls_cust_id,
				sls_order_dt,
				sls_ship_dt,
				sls_due_dt,
				sls_sales,
				sls_quantity,
				sls_price
		)

		select 
		sls_ord_num,
		sls_prd_key,
		sls_cust_id,
		CASE 
			 WHEN sls_order_dt <= 0 OR LEN(sls_order_dt) != 8 THEN NULL
			 ELSE CAST(CAST(sls_order_dt AS VARCHAR)AS DATE)
		END AS sls_order_dt,
		CASE 
			 WHEN sls_ship_dt <= 0 OR LEN(sls_ship_dt) != 8 THEN NULL
			 ELSE CAST(CAST(sls_ship_dt AS VARCHAR)AS DATE)
		END AS sls_ship_dt,
		CASE 
			 WHEN sls_due_dt <= 0 OR LEN(sls_due_dt) != 8 THEN NULL
			 ELSE CAST(CAST(sls_due_dt AS VARCHAR)AS DATE)
		END AS sls_due_dt,
		CASE 
			 WHEN sls_sales IS NULL OR sls_sales <= 0 OR sls_sales != sls_quantity * ABS(sls_price)
				THEN sls_quantity * ABS(sls_price)
			 ELSE sls_sales
		END AS sls_sales,	--Recalculate sales if original value is missing or incorrect
		sls_quantity,
		CASE 
			 WHEN sls_price IS NULL OR sls_price <= 0 
				THEN sls_sales/NULLIF(sls_quantity,0)
			 ELSE sls_price
		END AS sls_price	--Derive price if original value is invalid
		from BRONZE.crm_sales_details;
		SET @end_time = GETDATE();
		PRINT '>> Load Duration: ' + CAST(DATEDIFF(second, @start_time, @end_time)AS NVARCHAR) + 'seconds';
		PRINT '-----------';

		PRINT '------------------------------------------------------';
		PRINT 'Loading ERP Tables';
		PRINT '------------------------------------------------------';

		--loading silver.erp_CUST_AZ12
		SET @start_time = GETDATE();
		PRINT '>> Truncating table: silver.erp_CUST_AZ12';
		TRUNCATE TABLE silver.erp_CUST_AZ12;
		PRINT '>> Inserting Data into: silver.erp_CUST_AZ12';
		INSERT INTO Silver.erp_CUST_AZ12(
				CID,
				BDATE, 
				GEN
		)

		SELECT
		CASE WHEN CID LIKE 'NAS%' THEN SUBSTRING(CID, 4 , LEN(CID))
			 ELSE CID
		END AS CID,
		CASE WHEN BDATE > GETDATE() THEN NULL
			 ELSE BDATE
		END AS BDATE,
		CASE WHEN UPPER(TRIM(GEN)) IN ('F', 'FEMALE') THEN 'Female'
			 WHEN UPPER(TRIM(GEN)) IN ('M', 'MALE') THEN 'Male'
			ELSE 'n/a'
		END AS GEN
		FROM BRONZE.erp_CUST_AZ12;
		SET @end_time = GETDATE();
		PRINT '>> Load Duration: ' + CAST(DATEDIFF(second, @start_time, @end_time) AS NVARCHAR) + 'seconds';
		PRINT '-----------';

		--loading silver.erp_LOC_A101
		SET @start_time = GETDATE();
		PRINT '>> Truncating table: silver.erp_LOC_A101';
		TRUNCATE TABLE silver.erp_LOC_A101;
		PRINT '>> Inserting Data into: silver.erp_LOC_A101';
		INSERT INTO Silver.erp_LOC_A101(
				CID,
				CNTRY
		)

		select 
		REPLACE(CID, '-', '')CID,
		CASE 
			 WHEN TRIM(CNTRY) = 'DE' THEN 'Germany'
			 WHEN TRIM(CNTRY) IN ('US', 'USA') THEN 'United States'
			 WHEN TRIM(CNTRY) = '' OR CNTRY IS NULL THEN 'n/a'
			 ELSE TRIM(CNTRY)
		END AS CNTRY -- Normalize and Handle Missing or blank country codes
		from BRONZE.erp_LOC_A101;
		SET @end_time = GETDATE();
		PRINT '>> Load Duration: ' + CAST(DATEDIFF(second, @start_time, @end_time) AS NVARCHAR) + 'seconds';
		PRINT '-----------';

		--loading erp_PX_CAT_G1V2
		SET @start_time = GETDATE();
		PRINT '>> Truncating table: silver.erp_PX_CAT_G1V2';
		TRUNCATE TABLE silver.erp_PX_CAT_G1V2;
		PRINT '>> Inserting Data into: silver.erp_PX_CAT_G1V2';
		INSERT INTO Silver.erp_PX_CAT_G1V2
		(ID, CAT, SUBCAT, MAINTENANCE)

		SELECT
		ID,
		CAT,
		SUBCAT,
		MAINTENANCE
		from bronze.erp_PX_CAT_G1V2;
		SET @end_time = GETDATE();
		PRINT '>> Load Duration: ' + CAST(DATEDIFF(second, @start_time, @end_time)  AS NVARCHAR) + 'seconds';
		PRINT '-----------';

		SET @batch_end_time = GETDATE();
		PRINT '=========================================';
		PRINT 'Loading of Silver Layer is Completed';
		PRINT '  --Total Duration: ' + CAST(DATEDIFF(second, @batch_start_time, @batch_end_time)  AS NVARCHAR) + ' seconds';
		PRINT '=========================================';
	END TRY
	BEGIN CATCH
		PRINT '=========================================';
		PRINT 'ERROR OCCURED DURING LOADING BRONZE LAYER';
		PRINT 'Error Message' + ERROR_MESSAGE();
		PRINT 'Error Message' + CAST(ERROR_NUMBER() AS NVARCHAR);
		PRINT 'Error Message' + CAST(ERROR_STATE() AS NVARCHAR);
		PRINT '=========================================';
	END CATCH
END
