class Project < ActiveRecord::Base
  enum :status,
       {
         "פעיל" => 0,
         "הסתיים" => 1
       }
end
