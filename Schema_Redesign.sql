USE [Portfolio Projects]
/*Schema Redesign
Description: Fully normalized schema redesign addressing
            all structural gaps identified in the original
            Product Database Audit System schema */
----------------------------------------------------------------------------------
--Create order status table
CREATE TABLE Order_Status(order_status_id INT identity(1,1) primary key, 
                          order_status varchar(50) NOT NULL UNIQUE)

--Insert valid order status into the order status table
INSERT INTO Order_Status(order_status)
select 'Pending'
Union All Select 'Processing'
Union All Select 'Completed'
Union All Select 'Cancelled'
Union All Select 'Returned'

--select * from Order_Status

--Create categories table
CREATE TABLE Categories(Category_id INT Identity(1,1) primary key,
                        Category_name varchar(100) NOT NULL UNIQUE)

--Insert data into categories table
INSERT INTO Categories(Category_name)
SELECT 'Electronics'
UNION ALL SELECT 'Clothing'
UNION ALL SELECT 'Food'
UNION ALL SELECT 'Furniture'
UNION ALL SELECT 'Beauty'
UNION ALL SELECT 'Sports'

--Select * from Categories

--reference supplier_id as a foreign key in the products table
--Alter Product table to reference supplier id as a foreign key from suppliers table
--Add Is_Active column to products table and add CHECK Constraints for quantity column; qty cannot be negative
--Alter suppliers table to add created_at column
--Remove category column from products table and add a new column category_id to reference categories table.
ALTER TABLE products
ADD CONSTRAINT fk_products_suppliers
FOREIGN KEY(supplier_id) REFERENCES suppliers(supplier_id)

ALTER TABLE Suppliers
ADD created_at DATETIME DEFAULT GETDATE()

ALTER TABLE products
ADD Is_Active int not null default 1

ALTER TABLE products
ADD CONSTRAINT Check_quantity_positive
CHECK (stock_quantity >= 0)

ALTER TABLE products
DROP COLUMN category

ALTER TABLE products
ADD Category_id int,
CONSTRAINT fk_products_Categories
FOREIGN KEY (Category_id) REFERENCES Categories(Category_id)


--Create customers table for proper reference by orders table
CREATE TABLE Customers(Customer_id INT IDENTITY(1,1) PRIMARY KEY,
                       First_name varchar(100) NOT NULL,
					   Last_name varchar(100) NOT NULL,
					   Email varchar(150) UNIQUE,
					   Phone_Number varchar(20),
					   Region Varchar(100),
					   Is_Active INT DEFAULT 1,
					   Created_at DATETIME DEFAULT GETDATE() )

--Alter orders table to properly reference customer_id as a foreign key from Customers table,
--Reference product_id as foreign key from product table
--Remove 'status' column from orders table, Add order_status_id and reference order_status table
--remove product_id and quantity column from orders table
--Add Total order amount column
ALTER TABLE orders --If orders has a Customer_id that does not exist in Customers, the foreign key will fail
ADD CONSTRAINT FK_orders_customers
FOREIGN KEY (customer_id) REFERENCES Customers(Customer_id)

SELECT DISTINCT o.Customer_id
FROM orders o
LEFT JOIN Customers c ON o.Customer_id = c.customer_id
WHERE c.customer_id IS NULL;

ALTER TABLE orders
DROP COLUMN status

ALTER TABLE orders
ADD Order_status_id int
CONSTRAINT FK_orders_order_status
FOREIGN KEY (Order_status_id) REFERENCES Order_status(Order_status_id)

ALTER TABLE orders
DROP COLUMN product_id, quantity

ALTER TABLE orders
ADD Total_amount DECIMAL(10,2)


--Create order items table
CREATE TABLE Order_items(Order_item_id INT IDENTITY(1,1) PRIMARY KEY,
                   Order_id int not null,
				   Product_id int not null,
				   Quantity int not null CHECK (Quantity > 0),
				   Unit_price DECIMAL(10,2) NOT NULL CHECK (Unit_price > 0),
				   FOREIGN KEY (Order_id) REFERENCES orders(order_id),
				   FOREIGN KEY (Product_id) REFERENCES products(product_id) )
