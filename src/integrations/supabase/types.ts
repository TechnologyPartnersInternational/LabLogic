export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json | undefined }
  | Json[]

export type Database = {
  // Allows to automatically instantiate createClient with right options
  // instead of createClient<Database, { PostgrestVersion: 'XX' }>(URL, KEY)
  __InternalSupabase: {
    PostgrestVersion: "14.1"
  }
  public: {
    Tables: {
      audit_logs: {
        Row: {
          action: string
          actor_source: string
          created_at: string
          entity_id: string
          entity_type: string
          id: string
          ip_address: string | null
          new_value: Json | null
          organization_id: string | null
          previous_value: Json | null
          reason: string | null
          user_agent: string | null
          user_id: string | null
        }
        ComputedFields: never
        Insert: {
          action: string
          actor_source?: string
          created_at?: string
          entity_id: string
          entity_type: string
          id?: string
          ip_address?: string | null
          new_value?: Json | null
          organization_id?: string | null
          previous_value?: Json | null
          reason?: string | null
          user_agent?: string | null
          user_id?: string | null
        }
        Update: {
          action?: string
          actor_source?: string
          created_at?: string
          entity_id?: string
          entity_type?: string
          id?: string
          ip_address?: string | null
          new_value?: Json | null
          organization_id?: string | null
          previous_value?: Json | null
          reason?: string | null
          user_agent?: string | null
          user_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "audit_logs_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "audit_logs_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      calculation_rule_configs: {
        Row: {
          category: string
          created_at: string
          enabled: boolean
          id: string
          organization_id: string | null
          overrides: Json | null
          rule_id: string
          rule_name: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          category: string
          created_at?: string
          enabled?: boolean
          id?: string
          organization_id?: string | null
          overrides?: Json | null
          rule_id: string
          rule_name: string
          updated_at?: string
        }
        Update: {
          category?: string
          created_at?: string
          enabled?: boolean
          id?: string
          organization_id?: string | null
          overrides?: Json | null
          rule_id?: string
          rule_name?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "calculation_rule_configs_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      clients: {
        Row: {
          address: string | null
          contact_name: string | null
          created_at: string
          created_by: string | null
          email: string | null
          id: string
          name: string
          organization_id: string | null
          phone: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          address?: string | null
          contact_name?: string | null
          created_at?: string
          created_by?: string | null
          email?: string | null
          id?: string
          name: string
          organization_id?: string | null
          phone?: string | null
          updated_at?: string
        }
        Update: {
          address?: string | null
          contact_name?: string | null
          created_at?: string
          created_by?: string | null
          email?: string | null
          id?: string
          name?: string
          organization_id?: string | null
          phone?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "clients_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "clients_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      compliance_documents: {
        Row: {
          created_at: string
          created_by: string | null
          description: string | null
          document_number: string | null
          document_type: string
          expiry_date: string
          file_url: string | null
          id: string
          issue_date: string
          issuing_authority: string | null
          name: string
          notes: string | null
          organization_id: string | null
          reminder_days: number | null
          status: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          created_by?: string | null
          description?: string | null
          document_number?: string | null
          document_type: string
          expiry_date: string
          file_url?: string | null
          id?: string
          issue_date: string
          issuing_authority?: string | null
          name: string
          notes?: string | null
          organization_id?: string | null
          reminder_days?: number | null
          status?: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          created_by?: string | null
          description?: string | null
          document_number?: string | null
          document_type?: string
          expiry_date?: string
          file_url?: string | null
          id?: string
          issue_date?: string
          issuing_authority?: string | null
          name?: string
          notes?: string | null
          organization_id?: string | null
          reminder_days?: number | null
          status?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "compliance_documents_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "compliance_documents_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      departments: {
        Row: {
          analyte_groups: NonNullable<Json>
          created_at: string
          created_by: string | null
          icon: string
          id: string
          is_active: boolean
          name: string
          organization_id: string | null
          slug: string
          sort_order: number
        }
        ComputedFields: never
        Insert: {
          analyte_groups?: NonNullable<Json>
          created_at?: string
          created_by?: string | null
          icon?: string
          id?: string
          is_active?: boolean
          name: string
          organization_id?: string | null
          slug: string
          sort_order?: number
        }
        Update: {
          analyte_groups?: NonNullable<Json>
          created_at?: string
          created_by?: string | null
          icon?: string
          id?: string
          is_active?: boolean
          name?: string
          organization_id?: string | null
          slug?: string
          sort_order?: number
        }
        Relationships: [
          {
            foreignKeyName: "departments_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "departments_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      lab_settings: {
        Row: {
          created_at: string
          description: string | null
          id: string
          organization_id: string | null
          setting_key: string
          setting_value: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          description?: string | null
          id?: string
          organization_id?: string | null
          setting_key: string
          setting_value: string
          updated_at?: string
        }
        Update: {
          created_at?: string
          description?: string | null
          id?: string
          organization_id?: string | null
          setting_key?: string
          setting_value?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "lab_settings_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      methods: {
        Row: {
          code: string
          created_at: string
          description: string | null
          id: string
          name: string
          organization: string
          organization_id: string | null
        }
        ComputedFields: never
        Insert: {
          code: string
          created_at?: string
          description?: string | null
          id?: string
          name: string
          organization: string
          organization_id?: string | null
        }
        Update: {
          code?: string
          created_at?: string
          description?: string | null
          id?: string
          name?: string
          organization?: string
          organization_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "methods_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      notifications: {
        Row: {
          created_at: string
          dismissed: boolean
          entity_id: string | null
          entity_type: string | null
          id: string
          link: string | null
          message: string
          organization_id: string | null
          read: boolean
          source_user_id: string | null
          title: string
          type: string
          user_id: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          dismissed?: boolean
          entity_id?: string | null
          entity_type?: string | null
          id?: string
          link?: string | null
          message: string
          organization_id?: string | null
          read?: boolean
          source_user_id?: string | null
          title: string
          type?: string
          user_id: string
        }
        Update: {
          created_at?: string
          dismissed?: boolean
          entity_id?: string | null
          entity_type?: string | null
          id?: string
          link?: string | null
          message?: string
          organization_id?: string | null
          read?: boolean
          source_user_id?: string | null
          title?: string
          type?: string
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "notifications_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notifications_source_user_id_fkey"
            columns: ["source_user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "notifications_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      organizations: {
        Row: {
          accreditation: string | null
          created_at: string
          created_by: string | null
          id: string
          industry_suite: string | null
          logo_url: string | null
          name: string
          slug: string
        }
        ComputedFields: never
        Insert: {
          accreditation?: string | null
          created_at?: string
          created_by?: string | null
          id?: string
          industry_suite?: string | null
          logo_url?: string | null
          name: string
          slug: string
        }
        Update: {
          accreditation?: string | null
          created_at?: string
          created_by?: string | null
          id?: string
          industry_suite?: string | null
          logo_url?: string | null
          name?: string
          slug?: string
        }
        Relationships: [
          {
            foreignKeyName: "organizations_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      parameter_configs: {
        Row: {
          allowed_units: string[] | null
          canonical_unit: string
          created_at: string
          decimal_places: number
          significant_figures: number | null
          qc_field_blank_max: number | null
          qc_trip_blank_max: number | null
          qc_equipment_blank_max: number | null
          qc_duplicate_max_rpd: number | null
          qc_spike_min_recovery: number | null
          qc_spike_max_recovery: number | null
          qc_limit_reference: string | null
          qc_block_on_failure: boolean
          id: string
          loq: number
          matrix: string
          max_value: number | null
          mdl: number
          method_id: string
          min_value: number | null
          organization_id: string | null
          parameter_id: string
          report_below_mdl_as: string
          report_below_loq_as: string
          loq_reporting_reference: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          allowed_units?: string[] | null
          canonical_unit: string
          created_at?: string
          decimal_places?: number
          significant_figures?: number | null
          qc_field_blank_max?: number | null
          qc_trip_blank_max?: number | null
          qc_equipment_blank_max?: number | null
          qc_duplicate_max_rpd?: number | null
          qc_spike_min_recovery?: number | null
          qc_spike_max_recovery?: number | null
          qc_limit_reference?: string | null
          qc_block_on_failure?: boolean
          id?: string
          loq: number
          matrix: string
          max_value?: number | null
          mdl: number
          method_id: string
          min_value?: number | null
          organization_id?: string | null
          parameter_id: string
          report_below_mdl_as?: string
          report_below_loq_as?: string
          loq_reporting_reference?: string | null
          updated_at?: string
        }
        Update: {
          allowed_units?: string[] | null
          canonical_unit?: string
          created_at?: string
          decimal_places?: number
          significant_figures?: number | null
          qc_field_blank_max?: number | null
          qc_trip_blank_max?: number | null
          qc_equipment_blank_max?: number | null
          qc_duplicate_max_rpd?: number | null
          qc_spike_min_recovery?: number | null
          qc_spike_max_recovery?: number | null
          qc_limit_reference?: string | null
          qc_block_on_failure?: boolean
          id?: string
          loq?: number
          matrix?: string
          max_value?: number | null
          mdl?: number
          method_id?: string
          min_value?: number | null
          organization_id?: string | null
          parameter_id?: string
          report_below_mdl_as?: string
          report_below_loq_as?: string
          loq_reporting_reference?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "parameter_configs_method_id_fkey"
            columns: ["method_id"]
            isOneToOne: false
            referencedRelation: "methods"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "parameter_configs_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "parameter_configs_parameter_id_fkey"
            columns: ["parameter_id"]
            isOneToOne: false
            referencedRelation: "parameters"
            referencedColumns: ["id"]
          },
        ]
      }
      parameters: {
        Row: {
          abbreviation: string
          analyte_group: string
          cas_number: string | null
          created_at: string
          department_id: string | null
          id: string
          lab_section: Database["public"]["Enums"]["lab_section"]
          name: string
          organization_id: string | null
          result_type: Database["public"]["Enums"]["result_type"]
        }
        ComputedFields: never
        Insert: {
          abbreviation: string
          analyte_group: string
          cas_number?: string | null
          created_at?: string
          department_id?: string | null
          id?: string
          lab_section: Database["public"]["Enums"]["lab_section"]
          name: string
          organization_id?: string | null
          result_type?: Database["public"]["Enums"]["result_type"]
        }
        Update: {
          abbreviation?: string
          analyte_group?: string
          cas_number?: string | null
          created_at?: string
          department_id?: string | null
          id?: string
          lab_section?: Database["public"]["Enums"]["lab_section"]
          name?: string
          organization_id?: string | null
          result_type?: Database["public"]["Enums"]["result_type"]
        }
        Relationships: [
          {
            foreignKeyName: "parameters_department_id_fkey"
            columns: ["department_id"]
            isOneToOne: false
            referencedRelation: "departments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "parameters_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      pending_invitations: {
        Row: {
          accepted_at: string | null
          created_at: string
          email: string
          expires_at: string
          id: string
          invited_by: string | null
          organization_id: string | null
          roles: NonNullable<Json>
          token: string
        }
        ComputedFields: never
        Insert: {
          accepted_at?: string | null
          created_at?: string
          email: string
          expires_at?: string
          id?: string
          invited_by?: string | null
          organization_id?: string | null
          roles?: NonNullable<Json>
          token: string
        }
        Update: {
          accepted_at?: string | null
          created_at?: string
          email?: string
          expires_at?: string
          id?: string
          invited_by?: string | null
          organization_id?: string | null
          roles?: NonNullable<Json>
          token?: string
        }
        Relationships: [
          {
            foreignKeyName: "pending_invitations_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      profiles: {
        Row: {
          avatar_url: string | null
          created_at: string
          deactivated_at: string | null
          deactivated_by: string | null
          email: string
          full_name: string | null
          has_completed_tour: boolean
          id: string
          organization_id: string | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          avatar_url?: string | null
          created_at?: string
          deactivated_at?: string | null
          deactivated_by?: string | null
          email: string
          full_name?: string | null
          has_completed_tour?: boolean
          id: string
          organization_id?: string | null
          updated_at?: string
        }
        Update: {
          avatar_url?: string | null
          created_at?: string
          deactivated_at?: string | null
          deactivated_by?: string | null
          email?: string
          full_name?: string | null
          has_completed_tour?: boolean
          id?: string
          organization_id?: string | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "profiles_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      projects: {
        Row: {
          analyst_client_name_visible: boolean
          analysis_end_date: string | null
          analysis_start_date: string | null
          client_id: string
          code: string
          created_at: string
          created_by: string | null
          id: string
          location: string | null
          notes: string | null
          organization_id: string | null
          receipt_discrepancies: string | null
          received_by: string | null
          regulatory_program: string | null
          relinquished_by: string | null
          released_at: string | null
          released_by: string | null
          released_by_name: string | null
          release_notes: string | null
          results_issued_date: string | null
          sample_collection_date: string | null
          sample_receipt_date: string | null
          sampler_company: string | null
          sampler_name: string | null
          special_instructions: string | null
          status: string
          tat: string | null
          title: string
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          analyst_client_name_visible?: boolean
          analysis_end_date?: string | null
          analysis_start_date?: string | null
          client_id: string
          code: string
          created_at?: string
          created_by?: string | null
          id?: string
          location?: string | null
          notes?: string | null
          organization_id?: string | null
          receipt_discrepancies?: string | null
          received_by?: string | null
          regulatory_program?: string | null
          relinquished_by?: string | null
          released_at?: string | null
          released_by?: string | null
          released_by_name?: string | null
          release_notes?: string | null
          results_issued_date?: string | null
          sample_collection_date?: string | null
          sample_receipt_date?: string | null
          sampler_company?: string | null
          sampler_name?: string | null
          special_instructions?: string | null
          status?: string
          tat?: string | null
          title: string
          updated_at?: string
        }
        Update: {
          analyst_client_name_visible?: boolean
          analysis_end_date?: string | null
          analysis_start_date?: string | null
          client_id?: string
          code?: string
          created_at?: string
          created_by?: string | null
          id?: string
          location?: string | null
          notes?: string | null
          organization_id?: string | null
          receipt_discrepancies?: string | null
          received_by?: string | null
          regulatory_program?: string | null
          relinquished_by?: string | null
          released_at?: string | null
          released_by?: string | null
          released_by_name?: string | null
          release_notes?: string | null
          results_issued_date?: string | null
          sample_collection_date?: string | null
          sample_receipt_date?: string | null
          sampler_company?: string | null
          sampler_name?: string | null
          special_instructions?: string | null
          status?: string
          tat?: string | null
          title?: string
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "projects_client_id_fkey"
            columns: ["client_id"]
            isOneToOne: false
            referencedRelation: "clients"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "projects_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "projects_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      result_calculation_provenance: {
        Row: { id: string; result_id: string; organization_id: string; sample_id: string; rule_id: string; formula_version: string; rule_config: Json; target_metadata: Json; input_snapshots: Json; output_value: number; output_unit: string; calculated_by: string; calculated_at: string }
        ComputedFields: never
        Insert: { id?: string; result_id: string; organization_id: string; sample_id: string; rule_id: string; formula_version: string; rule_config: Json; target_metadata: Json; input_snapshots: Json; output_value: number; output_unit: string; calculated_by: string; calculated_at?: string }
        Update: { id?: string; result_id?: string; organization_id?: string; sample_id?: string; rule_id?: string; formula_version?: string; rule_config?: Json; target_metadata?: Json; input_snapshots?: Json; output_value?: number; output_unit?: string; calculated_by?: string; calculated_at?: string }
        Relationships: [{ foreignKeyName: "result_calculation_provenance_result_id_fkey"; columns: ["result_id"]; isOneToOne: false; referencedRelation: "results"; referencedColumns: ["id"] }]
      }
      qc_spike_assessments: {
        Row: {
          id: string
          organization_id: string
          sample_id: string
          native_sample_id: string
          parameter_config_id: string
          paired_at: string
          source_revisions: Json
          supersedes_id: string | null
          added_text: string
          added_concentration: number
          unit: string
          native_value: number
          spike_value: number
          batch_id: string
          recovery_percent: number
          limit_min: number | null
          limit_max: number | null
          limit_reference: string | null
          assessment: string
          reason: string
          recorded_by: string
          recorded_at: string
        }
        ComputedFields: never
        Insert: {
          id?: string
          organization_id: string
          sample_id: string
          native_sample_id: string
          parameter_config_id: string
          paired_at: string
          source_revisions: Json
          supersedes_id?: string | null
          added_text: string
          added_concentration: number
          unit: string
          native_value: number
          spike_value: number
          batch_id: string
          recovery_percent: number
          limit_min?: number | null
          limit_max?: number | null
          limit_reference?: string | null
          assessment: string
          reason: string
          recorded_by: string
          recorded_at?: string
        }
        Update: {
          id?: string
          organization_id?: string
          sample_id?: string
          native_sample_id?: string
          parameter_config_id?: string
          paired_at?: string
          source_revisions?: Json
          supersedes_id?: string | null
          added_text?: string
          added_concentration?: number
          unit?: string
          native_value?: number
          spike_value?: number
          batch_id?: string
          recovery_percent?: number
          limit_min?: number | null
          limit_max?: number | null
          limit_reference?: string | null
          assessment?: string
          reason?: string
          recorded_by?: string
          recorded_at?: string
        }
        Relationships: [
          { foreignKeyName: "qc_spike_assessments_organization_id_fkey"; columns: ["organization_id"]; isOneToOne: false; referencedRelation: "organizations"; referencedColumns: ["id"] },
          { foreignKeyName: "qc_spike_assessments_sample_id_fkey"; columns: ["sample_id"]; isOneToOne: false; referencedRelation: "samples"; referencedColumns: ["id"] },
          { foreignKeyName: "qc_spike_assessments_native_sample_id_fkey"; columns: ["native_sample_id"]; isOneToOne: false; referencedRelation: "samples"; referencedColumns: ["id"] },
          { foreignKeyName: "qc_spike_assessments_parameter_config_id_fkey"; columns: ["parameter_config_id"]; isOneToOne: false; referencedRelation: "parameter_configs"; referencedColumns: ["id"] },
          { foreignKeyName: "qc_spike_assessments_supersedes_id_fkey"; columns: ["supersedes_id"]; isOneToOne: false; referencedRelation: "qc_spike_assessments"; referencedColumns: ["id"] },
        ]
      }
      result_approval_snapshots: {
        Row: {
          result_id: string
          organization_id: string
          sample_id: string
          approved_at: string
          approved_by: string
          approver_name: string | null
          metadata: Json
          analytical_value: Json
        }
        ComputedFields: never
        Insert: {
          result_id: string
          organization_id: string
          sample_id: string
          approved_at: string
          approved_by: string
          approver_name?: string | null
          metadata: Json
          analytical_value: Json
        }
        Update: {
          result_id?: string
          organization_id?: string
          sample_id?: string
          approved_at?: string
          approved_by?: string
          approver_name?: string | null
          metadata?: Json
          analytical_value?: Json
        }
        Relationships: [
          {
            foreignKeyName: "result_approval_snapshots_result_id_fkey"
            columns: ["result_id"]
            isOneToOne: false
            referencedRelation: "results"
            referencedColumns: ["id"]
          },
        ]
      }
      report_refresh_signals: {
        Row: {
          organization_id: string
          project_id: string
          revision: string
        }
        ComputedFields: never
        Insert: {
          organization_id: string
          project_id: string
          revision?: string
        }
        Update: {
          organization_id?: string
          project_id?: string
          revision?: string
        }
        Relationships: [
          {
            foreignKeyName: "report_refresh_signals_project_id_fkey"
            columns: ["project_id"]
            isOneToOne: true
            referencedRelation: "projects"
            referencedColumns: ["id"]
          },
        ]
      }
      results: {
        Row: {
          analysis_date: string | null
          analyst_notes: string | null
          approval_notes: string | null
          approved_at: string | null
          approved_by: string | null
          batch_id: string | null
          calculation_provenance_id: string | null
          canonical_unit: string | null
          canonical_value: number | null
          created_at: string
          draft_edit_reason: string | null
          draft_edit_number: number
          draft_handover_history: Json
          submission_warning_explanation: Json | null
          entered_at: string | null
          entered_by: string | null
          entered_unit: string | null
          entered_value: string | null
          id: string
          instrument_id: string | null
          is_below_mdl: boolean | null
          is_calculated: boolean
          organization_id: string | null
          parameter_config_id: string
          previous_value: string | null
          qualifier: string | null
          rejected_at: string | null
          rejected_by: string | null
          rejection_reason: string | null
          review_notes: string | null
          reviewed_at: string | null
          reviewed_by: string | null
          revision_number: number | null
          revision_reason: string | null
          sample_id: string
          status: Database["public"]["Enums"]["result_status"]
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          analysis_date?: string | null
          analyst_notes?: string | null
          approval_notes?: string | null
          approved_at?: string | null
          approved_by?: string | null
          batch_id?: string | null
          calculation_provenance_id?: string | null
          canonical_unit?: string | null
          canonical_value?: number | null
          created_at?: string
          draft_edit_reason?: string | null
          draft_edit_number?: number
          draft_handover_history?: Json
          submission_warning_explanation?: Json | null
          entered_at?: string | null
          entered_by?: string | null
          entered_unit?: string | null
          entered_value?: string | null
          id?: string
          instrument_id?: string | null
          is_below_mdl?: boolean | null
          is_calculated?: boolean
          organization_id?: string | null
          parameter_config_id: string
          previous_value?: string | null
          qualifier?: string | null
          rejected_at?: string | null
          rejected_by?: string | null
          rejection_reason?: string | null
          review_notes?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          revision_number?: number | null
          revision_reason?: string | null
          sample_id: string
          status?: Database["public"]["Enums"]["result_status"]
          updated_at?: string
        }
        Update: {
          analysis_date?: string | null
          analyst_notes?: string | null
          approval_notes?: string | null
          approved_at?: string | null
          approved_by?: string | null
          batch_id?: string | null
          calculation_provenance_id?: string | null
          canonical_unit?: string | null
          canonical_value?: number | null
          created_at?: string
          draft_edit_reason?: string | null
          draft_edit_number?: number
          draft_handover_history?: Json
          submission_warning_explanation?: Json | null
          entered_at?: string | null
          entered_by?: string | null
          entered_unit?: string | null
          entered_value?: string | null
          id?: string
          instrument_id?: string | null
          is_below_mdl?: boolean | null
          is_calculated?: boolean
          organization_id?: string | null
          parameter_config_id?: string
          previous_value?: string | null
          qualifier?: string | null
          rejected_at?: string | null
          rejected_by?: string | null
          rejection_reason?: string | null
          review_notes?: string | null
          reviewed_at?: string | null
          reviewed_by?: string | null
          revision_number?: number | null
          revision_reason?: string | null
          sample_id?: string
          status?: Database["public"]["Enums"]["result_status"]
          updated_at?: string
        }
        Relationships: [
          { foreignKeyName: "results_calculation_provenance_id_fkey"; columns: ["calculation_provenance_id"]; isOneToOne: false; referencedRelation: "result_calculation_provenance"; referencedColumns: ["id"] },
          {
            foreignKeyName: "results_approved_by_fkey"
            columns: ["approved_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "results_entered_by_fkey"
            columns: ["entered_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "results_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "results_parameter_config_id_fkey"
            columns: ["parameter_config_id"]
            isOneToOne: false
            referencedRelation: "parameter_configs"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "results_rejected_by_fkey"
            columns: ["rejected_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "results_reviewed_by_fkey"
            columns: ["reviewed_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "results_sample_id_fkey"
            columns: ["sample_id"]
            isOneToOne: false
            referencedRelation: "samples"
            referencedColumns: ["id"]
          },
        ]
      }
      samples: {
        Row: {
          collection_date: string
          collection_time: string | null
          container_count: number | null
          container_type: string[] | null
          created_at: string
          created_by: string | null
          department_analysis_starts: Json
          depth: string | null
          field_id: string | null
          id: string
          location: string | null
          matrix: string
          organization_id: string | null
          preservation_type: string | null
          project_id: string
          qc_parent_sample_id: string | null
          qc_pair_reason: string | null
          qc_paired_by: string | null
          qc_paired_at: string | null
          sample_condition: Json | null
          sample_id: string
          sample_type: string
          status: Database["public"]["Enums"]["sample_status"]
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          collection_date: string
          collection_time?: string | null
          container_count?: number | null
          container_type?: string[] | null
          created_at?: string
          created_by?: string | null
          department_analysis_starts?: Json
          depth?: string | null
          field_id?: string | null
          id?: string
          location?: string | null
          matrix: string
          organization_id?: string | null
          preservation_type?: string | null
          project_id: string
          qc_parent_sample_id?: string | null
          qc_pair_reason?: string | null
          qc_paired_by?: string | null
          qc_paired_at?: string | null
          sample_condition?: Json | null
          sample_id: string
          sample_type?: string
          status?: Database["public"]["Enums"]["sample_status"]
          updated_at?: string
        }
        Update: {
          collection_date?: string
          collection_time?: string | null
          container_count?: number | null
          container_type?: string[] | null
          created_at?: string
          created_by?: string | null
          department_analysis_starts?: Json
          depth?: string | null
          field_id?: string | null
          id?: string
          location?: string | null
          matrix?: string
          organization_id?: string | null
          preservation_type?: string | null
          project_id?: string
          qc_parent_sample_id?: string | null
          qc_pair_reason?: string | null
          qc_paired_by?: string | null
          qc_paired_at?: string | null
          sample_condition?: Json | null
          sample_id?: string
          sample_type?: string
          status?: Database["public"]["Enums"]["sample_status"]
          updated_at?: string
        }
        Relationships: [
          { foreignKeyName: "samples_qc_parent_sample_id_fkey"; columns: ["qc_parent_sample_id"]; isOneToOne: false; referencedRelation: "samples"; referencedColumns: ["id"] },
          {
            foreignKeyName: "samples_created_by_fkey"
            columns: ["created_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "samples_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "samples_project_id_fkey"
            columns: ["project_id"]
            isOneToOne: false
            referencedRelation: "projects"
            referencedColumns: ["id"]
          },
        ]
      }
      lab_matrices: {
        Row: {
          organization_id: string
          code: string
          label: string
        }
        ComputedFields: never
        Insert: {
          organization_id: string
          code: string
          label: string
        }
        Update: {
          organization_id?: string
          code?: string
          label?: string
        }
        Relationships: []
      }
      lab_starter_packs: {
        Row: {
          organization_id: string
          pack_id: string
          installed_at: string
        }
        ComputedFields: never
        Insert: {
          organization_id: string
          pack_id: string
          installed_at?: string
        }
        Update: {
          organization_id?: string
          pack_id?: string
          installed_at?: string
        }
        Relationships: []
      }
      starter_packs: {
        Row: {
          id: string
          name: string
          description: string
        }
        ComputedFields: never
        Insert: {
          id: string
          name: string
          description: string
        }
        Update: {
          id?: string
          name?: string
          description?: string
        }
        Relationships: []
      }
      starter_pack_matrices: {
        Row: {
          pack_id: string
          code: string
          label: string
        }
        ComputedFields: never
        Insert: {
          pack_id: string
          code: string
          label: string
        }
        Update: {
          pack_id?: string
          code?: string
          label?: string
        }
        Relationships: []
      }
      industry_starter_profiles: {
        Row: {
          pack_id: string
          matrix: string
          parameter_name: string
          abbreviation: string
          lab_section: Database["public"]["Enums"]["lab_section"]
          analyte_group: string
          result_type: Database["public"]["Enums"]["result_type"]
          method_code: string
          method_name: string
          method_organization: string
          method_description: string
          reporting_unit: string
          reporting_basis: string
        }
        ComputedFields: never
        Insert: {
          pack_id: string
          matrix: string
          parameter_name: string
          abbreviation: string
          lab_section: Database["public"]["Enums"]["lab_section"]
          analyte_group: string
          result_type: Database["public"]["Enums"]["result_type"]
          method_code: string
          method_name: string
          method_organization: string
          method_description: string
          reporting_unit: string
          reporting_basis: string
        }
        Update: {
          pack_id?: string
          matrix?: string
          parameter_name?: string
          abbreviation?: string
          lab_section?: Database["public"]["Enums"]["lab_section"]
          analyte_group?: string
          result_type?: Database["public"]["Enums"]["result_type"]
          method_code?: string
          method_name?: string
          method_organization?: string
          method_description?: string
          reporting_unit?: string
          reporting_basis?: string
        }
        Relationships: []
      }
      starter_matrix_profiles: {
        Row: {
          matrix: string
          parameter_name: string
          lab_section: Database["public"]["Enums"]["lab_section"]
          method_code: string
          reporting_unit: string
          reporting_basis: string
        }
        ComputedFields: never
        Insert: {
          matrix: string
          parameter_name: string
          lab_section: Database["public"]["Enums"]["lab_section"]
          method_code: string
          reporting_unit: string
          reporting_basis: string
        }
        Update: {
          matrix?: string
          parameter_name?: string
          lab_section?: Database["public"]["Enums"]["lab_section"]
          method_code?: string
          reporting_unit?: string
          reporting_basis?: string
        }
        Relationships: []
      }
      test_package_parameters: {
        Row: {
          id: string
          organization_id: string | null
          parameter_id: string
          test_package_id: string
        }
        ComputedFields: never
        Insert: {
          id?: string
          organization_id?: string | null
          parameter_id: string
          test_package_id: string
        }
        Update: {
          id?: string
          organization_id?: string | null
          parameter_id?: string
          test_package_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "test_package_parameters_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "test_package_parameters_parameter_id_fkey"
            columns: ["parameter_id"]
            isOneToOne: false
            referencedRelation: "parameters"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "test_package_parameters_test_package_id_fkey"
            columns: ["test_package_id"]
            isOneToOne: false
            referencedRelation: "test_packages"
            referencedColumns: ["id"]
          },
        ]
      }
      test_packages: {
        Row: {
          created_at: string
          department_id: string | null
          description: string | null
          id: string
          lab_section: Database["public"]["Enums"]["lab_section"]
          matrices: string[]
          name: string
          organization_id: string | null
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          department_id?: string | null
          description?: string | null
          id?: string
          lab_section: Database["public"]["Enums"]["lab_section"]
          matrices: string[]
          name: string
          organization_id?: string | null
        }
        Update: {
          created_at?: string
          department_id?: string | null
          description?: string | null
          id?: string
          lab_section?: Database["public"]["Enums"]["lab_section"]
          matrices?: string[]
          name?: string
          organization_id?: string | null
        }
        Relationships: [
          {
            foreignKeyName: "test_packages_department_id_fkey"
            columns: ["department_id"]
            isOneToOne: false
            referencedRelation: "departments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "test_packages_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
      user_roles: {
        Row: {
          assigned_by: string | null
          created_at: string
          department_id: string | null
          id: string
          lab_section: Database["public"]["Enums"]["lab_section"] | null
          organization_id: string | null
          role: Database["public"]["Enums"]["lab_role"]
          user_id: string
        }
        ComputedFields: never
        Insert: {
          assigned_by?: string | null
          created_at?: string
          department_id?: string | null
          id?: string
          lab_section?: Database["public"]["Enums"]["lab_section"] | null
          organization_id?: string | null
          role: Database["public"]["Enums"]["lab_role"]
          user_id: string
        }
        Update: {
          assigned_by?: string | null
          created_at?: string
          department_id?: string | null
          id?: string
          lab_section?: Database["public"]["Enums"]["lab_section"] | null
          organization_id?: string | null
          role?: Database["public"]["Enums"]["lab_role"]
          user_id?: string
        }
        Relationships: [
          {
            foreignKeyName: "user_roles_assigned_by_fkey"
            columns: ["assigned_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "user_roles_department_id_fkey"
            columns: ["department_id"]
            isOneToOne: false
            referencedRelation: "departments"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "user_roles_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "user_roles_user_id_fkey"
            columns: ["user_id"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
        ]
      }
      validation_errors: {
        Row: {
          created_at: string
          error_code: string
          field: string | null
          id: string
          message: string
          organization_id: string | null
          override_reason: string | null
          resolved: boolean | null
          resolved_at: string | null
          resolved_by: string | null
          resolved_by_name: string | null
          resolved_result_updated_at: string | null
          result_id: string
          severity: string
        }
        ComputedFields: never
        Insert: {
          created_at?: string
          error_code: string
          field?: string | null
          id?: string
          message: string
          organization_id?: string | null
          override_reason?: string | null
          resolved?: boolean | null
          resolved_at?: string | null
          resolved_by?: string | null
          resolved_by_name?: string | null
          resolved_result_updated_at?: string | null
          result_id: string
          severity: string
        }
        Update: {
          created_at?: string
          error_code?: string
          field?: string | null
          id?: string
          message?: string
          organization_id?: string | null
          override_reason?: string | null
          resolved?: boolean | null
          resolved_at?: string | null
          resolved_by?: string | null
          resolved_by_name?: string | null
          resolved_result_updated_at?: string | null
          result_id?: string
          severity?: string
        }
        Relationships: [
          {
            foreignKeyName: "validation_errors_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "validation_errors_resolved_by_fkey"
            columns: ["resolved_by"]
            isOneToOne: false
            referencedRelation: "profiles"
            referencedColumns: ["id"]
          },
          {
            foreignKeyName: "validation_errors_result_id_fkey"
            columns: ["result_id"]
            isOneToOne: false
            referencedRelation: "results"
            referencedColumns: ["id"]
          },
        ]
      }
      validation_rule_configs: {
        Row: {
          category: string
          created_at: string
          description: string | null
          enabled: boolean
          id: string
          organization_id: string | null
          rule_id: string
          rule_name: string
          thresholds: Json | null
          updated_at: string
        }
        ComputedFields: never
        Insert: {
          category: string
          created_at?: string
          description?: string | null
          enabled?: boolean
          id?: string
          organization_id?: string | null
          rule_id: string
          rule_name: string
          thresholds?: Json | null
          updated_at?: string
        }
        Update: {
          category?: string
          created_at?: string
          description?: string | null
          enabled?: boolean
          id?: string
          organization_id?: string | null
          rule_id?: string
          rule_name?: string
          thresholds?: Json | null
          updated_at?: string
        }
        Relationships: [
          {
            foreignKeyName: "validation_rule_configs_organization_id_fkey"
            columns: ["organization_id"]
            isOneToOne: false
            referencedRelation: "organizations"
            referencedColumns: ["id"]
          },
        ]
      }
    }
    Views: {
      [_ in never]: never
    }
    Functions: {
      get_operational_client_name_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string }
        Returns: string | null
      }
      set_project_client_name_visibility_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _expected_client: string; _expected_updated_at: string; _expected_visible: boolean; _visible: boolean; _reason: string }
        Returns: boolean
      }
      initialize_validation_rules_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string }
        Returns: number
      }
      update_notification_inbox_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _action: string }
        Returns: number
      }
      save_lab_setting_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _key: string; _value: string }
        Returns: string
      }
      deactivate_laboratory_staff: {
        Args: { _expected_actor: string; _expected_lab: string; _staff_id: string; _reason: string }
        Returns: string
      }
      department_analysis_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _department_id: string }
        Returns: Json
      }
      start_department_analysis_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _department_id: string; _expected_sample_ids: string[] }
        Returns: Json
      }
      set_qc_parent_sample: {
        Args: { _expected_actor: string; _expected_lab: string; _sample_id: string; _expected_parent: string | null; _parent_id: string | null; _reason: string }
        Returns: undefined
      }
      set_qc_parent_sample_at_revision: {
        Args: { _expected_actor: string; _expected_lab: string; _sample_id: string; _expected_parent: string | null; _expected_paired_at: string | null; _parent_id: string | null; _reason: string }
        Returns: undefined
      }
      get_duplicate_qc_comparison_at_pair: {
        Args: { _expected_actor: string; _expected_lab: string; _sample_id: string; _expected_parent: string | null; _expected_paired_at: string | null }
        Returns: { parameter_config_id: string; parameter_name: string; unit: string | null; native_value: number | null; duplicate_value: number | null; rpd_percent: number | null; assessment: string }[]
      }
      get_recorded_spike_qc_assessment: {
        Args: { _expected_actor: string; _expected_lab: string; _sample_id: string; _expected_parent: string | null; _expected_paired_at: string | null }
        Returns: { parameter_config_id: string; parameter_name: string; unit: string | null; native_value: number | null; spike_value: number | null; batch_id: string | null; assessment: string; source_revisions: Json | null; limit_min: number | null; limit_max: number | null; limit_reference: string | null; recorded_id: string | null; added_concentration: string | null; recovery_percent: string | null; recorded_status: string | null; recorded_reason: string | null; recorded_by: string | null; recorded_at: string | null }[]
      }
      record_spike_qc_assessment: {
        Args: { _expected_actor: string; _expected_lab: string; _sample_id: string; _expected_parent: string; _expected_paired_at: string; _parameter_config_id: string; _source_revisions: Json; _expected_record_id: string | null; _added: string; _unit: string; _reason: string }
        Returns: string
      }
      get_matrix_spike_qc_evidence: {
        Args: { _expected_actor: string; _expected_lab: string; _sample_id: string; _expected_parent: string | null; _expected_paired_at: string | null }
        Returns: { parameter_config_id: string; parameter_name: string; unit: string | null; native_value: number | null; spike_value: number | null; batch_id: string | null; assessment: string }[]
      }
      get_blank_qc_evidence: {
        Args: { _expected_actor: string; _expected_lab: string; _sample_id: string; _expected_type: string }
        Returns: { parameter_config_id: string; parameter_name: string; unit: string | null; quantified_value: number | null; mdl: number | null; loq: number | null; batch_id: string | null; assessment: string }[]
      }
      get_duplicate_qc_comparison: {
        Args: { _expected_actor: string; _expected_lab: string; _sample_id: string }
        Returns: { parameter_config_id: string; parameter_name: string; unit: string | null; native_value: number | null; duplicate_value: number | null; rpd_percent: number | null; assessment: string }[]
      }
      restore_starter_catalogue: {
        Args: { _expected_actor: string; _expected_lab: string }
        Returns: Json
      }
      create_lab_matrix: {
        Args: { _expected_actor: string; _expected_lab: string; _code: string; _label: string }
        Returns: string
      }
      configure_existing_lab_workspace: {
        Args: { _expected_actor: string; _expected_lab: string; _pack: string; _departments: Json; _settings: Json }
        Returns: Json
      }
      install_lab_starter_packs: {
        Args: { _expected_actor: string; _expected_lab: string; _packs: string[] }
        Returns: Json
      }
      get_lab_matrix_catalogue: {
        Args: { _expected_actor: string; _expected_lab: string }
        Returns: Json
      }
      register_laboratory_workspace: {
        Args: { _user_id: string; _org_name: string; _org_slug: string; _packs: string[]; _departments: Json }
        Returns: string
      }
      register_organization_with_packs: {
        Args: { _user_id: string; _org_name: string; _org_slug: string; _packs: string[] }
        Returns: string
      }
      create_test_package_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _name: string; _department_id: string; _matrix: string; _config_ids: string[] }
        Returns: string
      }
      resolve_test_package_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _package_id: string; _matrix: string }
        Returns: string[]
      }
      configure_parameter_matrices: {
        Args: { _expected_actor: string; _expected_lab: string; _parameter_id: string; _configs: Json }
        Returns: number
      }
      configure_starter_matrix_tests: {
        Args: {
          _expected_actor: string
          _expected_lab: string
          _matrix: string
          _configs: Json
        }
        Returns: number
      }
      create_parameter_with_matrices: {
        Args: { _expected_actor: string; _expected_lab: string; _parameter: Json; _configs: Json }
        Returns: string
      }
      get_sample_cancellation_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _sample_id: string }
        Returns: Json
      }
      apply_sample_cancellation_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _sample_id: string; _expected_request: string | null; _expected_token: string; _action: string; _reason: string }
        Returns: string
      }
      get_sample_custody_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _sample_id: string }
        Returns: Json
      }
      set_sample_custody_policy_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _sample_id: string; _expected_policy: string | null; _retention_days: number; _retention_anchor: string; _reason: string }
        Returns: string
      }
      record_sample_custody_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _sample_id: string; _expected_event: string | null; _expected_policy: string | null; _details: Json }
        Returns: string
      }
      correct_sample_registration_labels: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _sample_id: string; _expected_updated_at: string; _field_id: string; _location: string; _depth: string }
        Returns: string
      }
      remove_unused_sample_test: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _result_id: string; _expected_updated_at: string }
        Returns: string
      }
      register_samples_with_tests: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _samples: Json; _config_ids: string[] }
        Returns: number
      }
      accept_invitation: {
        Args: { _token: string; _user_id: string }
        Returns: boolean
      }
      create_notification: {
        Args: {
          _entity_id?: string
          _entity_type?: string
          _link?: string
          _message: string
          _source_user_id?: string
          _title: string
          _type?: string
          _user_id: string
        }
        Returns: string
      }
      get_invitation_context: {
        Args: { _token: string; _slug?: string }
        Returns: {
          id: string
          email: string
          roles: Json
          expires_at: string
          organization_id: string
          name: string
          slug: string
        }[]
      }
      get_invitation_by_token: {
        Args: { _token: string }
        Returns: {
          email: string
          expires_at: string
          id: string
          organization_id: string
          roles: Json
        }[]
      }
      get_my_org_id: { Args: Record<PropertyKey, never>; Returns: string }
      get_org_by_slug: {
        Args: { _slug: string }
        Returns: {
          id: string
          industry_suite: string
          logo_url: string
          name: string
          slug: string
        }[]
      }
      get_user_departments: { Args: { _user_id: string }; Returns: string[] }
      get_user_lab_sections: {
        Args: { _user_id: string }
        Returns: Database["public"]["Enums"]["lab_section"][]
      }
      has_role: {
        Args: {
          _role: Database["public"]["Enums"]["lab_role"]
          _user_id: string
        }
        Returns: boolean
      }
      is_admin: { Args: { _user_id: string }; Returns: boolean }
      is_analyst: { Args: { _user_id: string }; Returns: boolean }
      is_analyst_for_department: {
        Args: { _department_id: string; _user_id: string }
        Returns: boolean
      }
      is_analyst_for_section: {
        Args: {
          _section: Database["public"]["Enums"]["lab_section"]
          _user_id: string
        }
        Returns: boolean
      }
      is_lab_supervisor: { Args: { _user_id: string }; Returns: boolean }
      is_qa_officer: { Args: { _user_id: string }; Returns: boolean }
      is_result_editable: { Args: { _result_id: string }; Returns: boolean }
      persist_hardness_result: {
        Args: { _project_id: string; _result_id: string; _expected_updated_at: string }
        Returns: number
      }
      persist_calculation_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _result_id: string; _expected_updated_at: string }
        Returns: number
      }
      reopen_approval_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _result_id: string; _expected_updated_at: string; _expected_approved_at: string; _reason: string }
        Returns: undefined
      }
      hardness_provenance_current: {
        Args: { _result_id: string; _provenance_id: string; _check_config: boolean }
        Returns: boolean
      }
      reopen_approved_result: {
        Args: { _project_id: string; _result_id: string; _expected_updated_at: string; _expected_approved_at: string; _reason: string }
        Returns: undefined
      }
      result_feedback_history_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _result_id: string; _expected_updated_at: string; _before_created_at?: string; _before_id?: string }
        Returns: { id: string; organization_id: string; result_id: string; result_updated_at: string; created_at: string; event_kind: string; actor_id: string | null; actor_name: string | null; actor_source: string; from_status: string; to_status: string; reason: string | null; analyst_note: string | null }[]
      }
      read_recorded_validation_flags_for_actor: {
        Args: { _expected_actor:string; _expected_lab:string; _after?:string|null }
        Returns: { id:string; actor_id:string; organization_id:string; project_id:string; project_code:string; sample_name:string; parameter_name:string; result_id:string; result_updated_at:string; code:string; message:string; severity:string; created_at:string; resolved:boolean|null; reason:string|null; resolved_by:string|null; resolved_at:string|null; resolved_by_name:string|null; resolved_result_updated_at:string|null; can_acknowledge:boolean }[]
      }
      acknowledge_recorded_validation_flag_for_actor: {
        Args: { _expected_actor:string; _expected_lab:string; _project_id:string; _flag_id:string; _expected_result_updated_at:string; _reason:string }
        Returns: string
      }
      review_result_evidence_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _result_ids: string[] }
        Returns: { result_id: string; result_updated_at: string; analyst_name: string | null; flag_count: number; flags: Json; proof: Json }[]
      }
      approve_confirmed_review_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _stage: Database['public']['Enums']['result_status']; _items: Json; _snapshot: Json }
        Returns: number
      }
      transition_review_results_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _stage: Database['public']['Enums']['result_status']; _action: string; _items: Json }
        Returns: number
      }
      draft_handover_candidates_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _department_id: string; _result_id: string; _expected_revision: string }
        Returns: { id: string; name: string }[]
      }
      transfer_draft_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _department_id: string; _result_id: string; _expected_revision: string; _recipient: string; _reason: string }
        Returns: Json
      }
      read_draft_submission_warnings_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _department_id: string; _result_ids: string[] }
        Returns: Json
      }
      submit_draft_results_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _department_id: string; _items: Json }
        Returns: number
      }
      transition_review_results: {
        Args: { _project_id: string; _stage: Database['public']['Enums']['result_status']; _action: string; _items: Json }
        Returns: number
      }
      submit_draft_results: {
        Args: { _project_id: string; _department_id: string; _items: Json }
        Returns: number
      }
      save_draft_results_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _updates: Json }
        Returns: number
      }
      save_draft_results: {
        Args: { _project_id: string; _updates: Json }
        Returns: number
      }
      get_issued_certificate: { Args: { _project_id: string }; Returns: string | null }
      get_issued_certificate_version: { Args: { _project_id: string; _version?: number | null }; Returns: string | null }
      update_validation_rule_for_actor: { Args: { _expected_actor: string; _expected_lab: string; _id: string; _expected_updated_at: string; _expected_enabled: boolean; _expected_thresholds: Json; _enabled: boolean; _thresholds: Json }; Returns: boolean }
      update_calculation_rule_for_actor: { Args: { _expected_actor: string; _expected_lab: string; _id: string; _expected_updated_at: string; _expected_enabled: boolean; _expected_overrides: Json; _enabled: boolean; _overrides: Json }; Returns: boolean }
      get_analytical_amendment_review_for_actor: { Args: { _expected_actor:string; _expected_lab:string; _project_id:string }; Returns: Json }
      transition_analytical_amendment_for_actor: { Args: { _expected_actor:string; _expected_lab:string; _project_id:string; _request_id:string; _result_id:string; _revision:number; _event_no:number; _token:string; _action:string; _reason:string }; Returns: number }
      get_analytical_amendment_work_for_actor: { Args: { _expected_actor:string; _expected_lab:string; _project_id:string; _department_id:string }; Returns: Json }
      record_analytical_amendment_candidate_for_actor: { Args: { _expected_actor:string; _expected_lab:string; _project_id:string; _department_id:string; _request_id:string; _result_id:string; _source_version:number; _source_pdf_sha256:string; _expected_revision:number; _value:string; _reason:string }; Returns: number }
      get_analytical_amendment_distribution_for_actor: { Args: { _expected_actor:string; _expected_lab:string; _project_id:string; _request_id:string }; Returns: Json }
      record_analytical_amendment_recipient_set_for_actor: { Args: { _expected_actor:string; _expected_lab:string; _project_id:string; _request_id:string; _version:number; _source_hash:string; _amended_hash:string; _reference:string; _recipients:Json; _confirmed:boolean }; Returns: number }
      record_analytical_amendment_notice_for_actor: { Args: { _expected_actor:string; _expected_lab:string; _project_id:string; _request_id:string; _version:number; _amended_hash:string; _recipient_no:number; _dispatch_reference:string; _dispatched_at:string; _confirmed:boolean }; Returns: number }
      get_analytical_amendment_register_for_actor: { Args: { _expected_actor:string; _expected_lab:string; _project_id:string }; Returns: Json }
      request_analytical_amendment_for_actor: { Args: { _expected_actor:string; _expected_lab:string; _project_id:string; _request_id:string; _source_version:number; _source_pdf_sha256:string; _result_ids:string[]; _reason:string }; Returns: string }
      cancel_analytical_amendment_for_actor: { Args: { _expected_actor:string; _expected_lab:string; _project_id:string; _request_id:string; _reason:string }; Returns: string }
      get_scoped_report_register_for_actor: { Args: { _expected_actor: string; _expected_lab: string; _project_id: string }; Returns: Json }
      get_scoped_report_for_actor: { Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _report_id: string }; Returns: string | null }
      get_issued_certificate_for_actor: { Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _version?: number | null }; Returns: string | null }
      export_released_project_records: { Args: { _project_id: string }; Returns: string }
      export_laboratory_records: { Args: Record<PropertyKey, never>; Returns: string }
      export_laboratory_archive_page: { Args: { _expected_actor: string; _expected_lab: string; _collection: string; _after?: string | null; _limit?: number }; Returns: string }
      department_work_order_for_actor: {
        Args: { _expected_actor:string; _expected_lab:string; _project_id:string; _department_id:string }
        Returns: Json
      }
      read_audit_page: {
        Args: { _expected_actor: string; _expected_lab: string; _entity_type?: string | null; _entity_id?: string | null; _before_created_at?: string | null; _before_id?: string | null }
        Returns: { id: string; organization_id: string; created_at: string; entity_type: string; entity_id: string; action: string; user_id: string | null; actor_source: string; actor_name: string | null; reason: string | null; previous_text: string | null; new_text: string | null }[]
      }
      get_project_release_readiness_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string }
        Returns: Json
      }
      release_project_for_actor: {
        Args: { _expected_actor: string; _expected_lab: string; _project_id: string; _release_notes?: string }
        Returns: undefined
      }
      release_project: {
        Args: { _project_id: string; _release_notes?: string }
        Returns: undefined
      }
      register_organization: {
        Args: {
          _accreditation?: string
          _industry_suite?: string
          _logo_url?: string
          _org_name: string
          _org_slug: string
          _user_id: string
        }
        Returns: string
      }
    }
    Enums: {
      lab_role:
        | "wet_chemistry_analyst"
        | "instrumentation_analyst"
        | "microbiology_analyst"
        | "lab_supervisor"
        | "qa_officer"
        | "admin"
      lab_section: "wet_chemistry" | "instrumentation" | "microbiology"
      matrix_type:
        | "water"
        | "wastewater"
        | "sediment"
        | "soil"
        | "air"
        | "sludge"
        | "surface_water"
        | "groundwater"
        | "stormwater"
        | "borehole_water"
        | "vegetation"
        | "fish"
        | "seawater"
      result_status:
        | "draft"
        | "pending_review"
        | "reviewed"
        | "approved"
        | "rejected"
        | "revision_required"
      result_type: "numeric" | "presence_absence" | "mpn" | "cfu" | "text"
      sample_status: "received" | "in_progress" | "completed" | "released" | "cancelled"
    }
    CompositeTypes: {
      [_ in never]: never
    }
  }
}

type DatabaseWithoutInternals = Omit<Database, "__InternalSupabase">

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] &
        DefaultSchema["Views"])
    ? (DefaultSchema["Tables"] &
        DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
        Row: infer R
      }
      ? R
      : never
    : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Insert: infer I
      }
      ? I
      : never
    : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends (DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never) = never,
> = DefaultSchemaTableNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
    ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
        Update: infer U
      }
      ? U
      : never
    : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends (DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never) = never,
> = DefaultSchemaEnumNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
    ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
    : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends (PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never) = never,
> = PublicCompositeTypeNameOrOptions extends {
  schema: keyof DatabaseWithoutInternals
}
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
    ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
    : never

export const Constants = {
  public: {
    Enums: {
      lab_role: [
        "wet_chemistry_analyst",
        "instrumentation_analyst",
        "microbiology_analyst",
        "lab_supervisor",
        "qa_officer",
        "admin",
      ],
      lab_section: ["wet_chemistry", "instrumentation", "microbiology"],
      matrix_type: [
        "water",
        "wastewater",
        "sediment",
        "soil",
        "air",
        "sludge",
        "surface_water",
        "groundwater",
        "stormwater",
        "borehole_water",
        "vegetation",
        "fish",
        "seawater",
      ],
      result_status: [
        "draft",
        "pending_review",
        "reviewed",
        "approved",
        "rejected",
        "revision_required",
      ],
      result_type: ["numeric", "presence_absence", "mpn", "cfu", "text"],
      sample_status: ["received", "in_progress", "completed", "released", "cancelled"],
    },
  },
} as const
